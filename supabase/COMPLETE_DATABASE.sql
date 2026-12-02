-- COMPLETE DATABASE REBUILD SNAPSHOT
-- Generated from the ordered Supabase migration chain in this repository.
-- IMPORTANT:
-- 1) This file is for a completely EMPTY Supabase database only.
-- 2) Preferred/recommended deployment is: supabase db push (uses the individual
--    files in supabase/migrations and records migration history correctly).
-- 3) If this snapshot is executed manually in the SQL Editor, DO NOT later run
--    supabase db push against the same database unless migration history has
--    been reconciled deliberately.
-- 4) This is a generated snapshot, not an incremental migration.
-- 5) Historical source files remain authoritative and are not modified.



-- =====================================================================
-- SOURCE MIGRATION: 20260708094803_0abf76e5-e999-489c-9f9f-af2ec48c2447.sql
-- =====================================================================


-- =====================================================
-- ENUMS
-- =====================================================
CREATE TYPE public.app_role AS ENUM (
  'owner', 'manager', 'accountant', 'cashier', 'warehouse', 'waiter'
);

-- =====================================================
-- HELPER: updated_at trigger fn
-- =====================================================
CREATE OR REPLACE FUNCTION public.set_updated_at()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  NEW.updated_at = now();
  RETURN NEW;
END;
$$;

-- =====================================================
-- TENANTS
-- =====================================================
CREATE TABLE public.tenants (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name TEXT NOT NULL,
  logo_url TEXT,
  currency TEXT NOT NULL DEFAULT 'SAR',
  tax_rate NUMERIC(5,2) NOT NULL DEFAULT 15.00,
  owner_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.tenants TO authenticated;
GRANT ALL ON public.tenants TO service_role;
ALTER TABLE public.tenants ENABLE ROW LEVEL SECURITY;

CREATE TRIGGER trg_tenants_updated_at
BEFORE UPDATE ON public.tenants
FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- =====================================================
-- PROFILES
-- =====================================================
CREATE TABLE public.profiles (
  id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  tenant_id UUID REFERENCES public.tenants(id) ON DELETE SET NULL,
  branch_id UUID,
  full_name TEXT,
  phone TEXT,
  avatar_url TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.profiles TO authenticated;
GRANT ALL ON public.profiles TO service_role;
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;

CREATE TRIGGER trg_profiles_updated_at
BEFORE UPDATE ON public.profiles
FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- =====================================================
-- USER ROLES (separate table for security)
-- =====================================================
CREATE TABLE public.user_roles (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  tenant_id UUID NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  role public.app_role NOT NULL,
  branch_id UUID,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (user_id, tenant_id, role)
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.user_roles TO authenticated;
GRANT ALL ON public.user_roles TO service_role;
ALTER TABLE public.user_roles ENABLE ROW LEVEL SECURITY;

-- =====================================================
-- SECURITY DEFINER HELPERS (prevent RLS recursion)
-- =====================================================
CREATE OR REPLACE FUNCTION public.has_role(_user_id UUID, _tenant_id UUID, _role public.app_role)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.user_roles
    WHERE user_id = _user_id AND tenant_id = _tenant_id AND role = _role
  );
$$;

CREATE OR REPLACE FUNCTION public.is_tenant_member(_user_id UUID, _tenant_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.user_roles
    WHERE user_id = _user_id AND tenant_id = _tenant_id
  );
$$;

CREATE OR REPLACE FUNCTION public.is_tenant_admin(_user_id UUID, _tenant_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.user_roles
    WHERE user_id = _user_id AND tenant_id = _tenant_id AND role IN ('owner','manager')
  );
$$;

-- =====================================================
-- BRANCHES
-- =====================================================
CREATE TABLE public.branches (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id UUID NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  address TEXT,
  phone TEXT,
  tax_number TEXT,
  currency TEXT NOT NULL DEFAULT 'SAR',
  logo_url TEXT,
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.branches TO authenticated;
GRANT ALL ON public.branches TO service_role;
ALTER TABLE public.branches ENABLE ROW LEVEL SECURITY;

CREATE TRIGGER trg_branches_updated_at
BEFORE UPDATE ON public.branches
FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE INDEX idx_branches_tenant ON public.branches(tenant_id);

-- =====================================================
-- CATEGORIES
-- =====================================================
CREATE TABLE public.categories (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id UUID NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  icon TEXT,
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.categories TO authenticated;
GRANT ALL ON public.categories TO service_role;
ALTER TABLE public.categories ENABLE ROW LEVEL SECURITY;

CREATE TRIGGER trg_categories_updated_at
BEFORE UPDATE ON public.categories
FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE INDEX idx_categories_tenant ON public.categories(tenant_id);

-- =====================================================
-- PRODUCTS
-- =====================================================
CREATE TABLE public.products (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id UUID NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  category_id UUID REFERENCES public.categories(id) ON DELETE SET NULL,
  name TEXT NOT NULL,
  sku TEXT,
  image_url TEXT,
  cost_price NUMERIC(12,2) NOT NULL DEFAULT 0,
  sale_price NUMERIC(12,2) NOT NULL DEFAULT 0,
  unit TEXT NOT NULL DEFAULT 'piece',
  min_stock NUMERIC(12,2) NOT NULL DEFAULT 0,
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.products TO authenticated;
GRANT ALL ON public.products TO service_role;
ALTER TABLE public.products ENABLE ROW LEVEL SECURITY;

CREATE TRIGGER trg_products_updated_at
BEFORE UPDATE ON public.products
FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE INDEX idx_products_tenant ON public.products(tenant_id);
CREATE INDEX idx_products_category ON public.products(category_id);

-- =====================================================
-- RLS POLICIES
-- =====================================================

-- tenants: members can read, owner can update, anyone authenticated can insert (during onboarding)
CREATE POLICY "Members can view their tenant" ON public.tenants
  FOR SELECT TO authenticated
  USING (public.is_tenant_member(auth.uid(), id) OR owner_id = auth.uid());

CREATE POLICY "Authenticated can create tenant" ON public.tenants
  FOR INSERT TO authenticated
  WITH CHECK (owner_id = auth.uid());

CREATE POLICY "Owner can update tenant" ON public.tenants
  FOR UPDATE TO authenticated
  USING (public.has_role(auth.uid(), id, 'owner'))
  WITH CHECK (public.has_role(auth.uid(), id, 'owner'));

CREATE POLICY "Owner can delete tenant" ON public.tenants
  FOR DELETE TO authenticated
  USING (owner_id = auth.uid());

-- profiles: user can see own profile; tenant admins can see tenant profiles
CREATE POLICY "Users can view own profile" ON public.profiles
  FOR SELECT TO authenticated
  USING (id = auth.uid());

CREATE POLICY "Tenant admins can view tenant profiles" ON public.profiles
  FOR SELECT TO authenticated
  USING (tenant_id IS NOT NULL AND public.is_tenant_admin(auth.uid(), tenant_id));

CREATE POLICY "Users can insert own profile" ON public.profiles
  FOR INSERT TO authenticated
  WITH CHECK (id = auth.uid());

CREATE POLICY "Users can update own profile" ON public.profiles
  FOR UPDATE TO authenticated
  USING (id = auth.uid())
  WITH CHECK (id = auth.uid());

CREATE POLICY "Tenant admins can update tenant profiles" ON public.profiles
  FOR UPDATE TO authenticated
  USING (tenant_id IS NOT NULL AND public.is_tenant_admin(auth.uid(), tenant_id))
  WITH CHECK (tenant_id IS NOT NULL AND public.is_tenant_admin(auth.uid(), tenant_id));

-- user_roles: user sees own roles; admins see tenant roles; only owner mutates
CREATE POLICY "Users view own roles" ON public.user_roles
  FOR SELECT TO authenticated
  USING (user_id = auth.uid());

CREATE POLICY "Tenant admins view tenant roles" ON public.user_roles
  FOR SELECT TO authenticated
  USING (public.is_tenant_admin(auth.uid(), tenant_id));

CREATE POLICY "Owner manages roles" ON public.user_roles
  FOR ALL TO authenticated
  USING (public.has_role(auth.uid(), tenant_id, 'owner'))
  WITH CHECK (public.has_role(auth.uid(), tenant_id, 'owner'));

-- Allow a user to bootstrap themselves as owner when creating a tenant
CREATE POLICY "User bootstraps own owner role" ON public.user_roles
  FOR INSERT TO authenticated
  WITH CHECK (user_id = auth.uid() AND role = 'owner');

-- branches
CREATE POLICY "Tenant members view branches" ON public.branches
  FOR SELECT TO authenticated
  USING (public.is_tenant_member(auth.uid(), tenant_id));

CREATE POLICY "Tenant admins manage branches" ON public.branches
  FOR ALL TO authenticated
  USING (public.is_tenant_admin(auth.uid(), tenant_id))
  WITH CHECK (public.is_tenant_admin(auth.uid(), tenant_id));

-- categories
CREATE POLICY "Tenant members view categories" ON public.categories
  FOR SELECT TO authenticated
  USING (public.is_tenant_member(auth.uid(), tenant_id));

CREATE POLICY "Tenant admins manage categories" ON public.categories
  FOR ALL TO authenticated
  USING (public.is_tenant_admin(auth.uid(), tenant_id))
  WITH CHECK (public.is_tenant_admin(auth.uid(), tenant_id));

-- products
CREATE POLICY "Tenant members view products" ON public.products
  FOR SELECT TO authenticated
  USING (public.is_tenant_member(auth.uid(), tenant_id));

CREATE POLICY "Tenant admins manage products" ON public.products
  FOR ALL TO authenticated
  USING (public.is_tenant_admin(auth.uid(), tenant_id))
  WITH CHECK (public.is_tenant_admin(auth.uid(), tenant_id));

-- =====================================================
-- AUTO-CREATE PROFILE ON SIGNUP
-- =====================================================
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  INSERT INTO public.profiles (id, full_name)
  VALUES (
    NEW.id,
    COALESCE(NEW.raw_user_meta_data->>'full_name', split_part(NEW.email, '@', 1))
  )
  ON CONFLICT (id) DO NOTHING;
  RETURN NEW;
END;
$$;

CREATE TRIGGER on_auth_user_created
AFTER INSERT ON auth.users
FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();


-- =====================================================================

-- SOURCE MIGRATION: 20260708094827_ba868018-6233-4a11-b86d-ec87b34d165f.sql
-- =====================================================================


REVOKE EXECUTE ON FUNCTION public.has_role(UUID, UUID, public.app_role) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.is_tenant_member(UUID, UUID) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.is_tenant_admin(UUID, UUID) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.handle_new_user() FROM PUBLIC, anon, authenticated;


-- =====================================================================

-- SOURCE MIGRATION: 20260708094855_2d42d4d3-974b-41f1-a822-d4af29ba3fa4.sql
-- =====================================================================


-- Storage policies for restaurant-assets bucket
-- Path convention: {tenant_id}/{...}

CREATE POLICY "Tenant members read their assets"
ON storage.objects FOR SELECT TO authenticated
USING (
  bucket_id = 'restaurant-assets'
  AND public.is_tenant_member(auth.uid(), ((storage.foldername(name))[1])::uuid)
);

CREATE POLICY "Tenant admins upload assets"
ON storage.objects FOR INSERT TO authenticated
WITH CHECK (
  bucket_id = 'restaurant-assets'
  AND public.is_tenant_admin(auth.uid(), ((storage.foldername(name))[1])::uuid)
);

CREATE POLICY "Tenant admins update assets"
ON storage.objects FOR UPDATE TO authenticated
USING (
  bucket_id = 'restaurant-assets'
  AND public.is_tenant_admin(auth.uid(), ((storage.foldername(name))[1])::uuid)
);

CREATE POLICY "Tenant admins delete assets"
ON storage.objects FOR DELETE TO authenticated
USING (
  bucket_id = 'restaurant-assets'
  AND public.is_tenant_admin(auth.uid(), ((storage.foldername(name))[1])::uuid)
);


-- =====================================================================

-- SOURCE MIGRATION: 20260708095952_8c2590f8-b111-43db-9c5b-240523fb0b88.sql
-- =====================================================================


GRANT SELECT, INSERT, UPDATE, DELETE ON public.tenants TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.profiles TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.user_roles TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.branches TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.categories TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.products TO authenticated;

GRANT ALL ON public.tenants TO service_role;
GRANT ALL ON public.profiles TO service_role;
GRANT ALL ON public.user_roles TO service_role;
GRANT ALL ON public.branches TO service_role;
GRANT ALL ON public.categories TO service_role;
GRANT ALL ON public.products TO service_role;


-- =====================================================================

-- SOURCE MIGRATION: 20260708100059_a041ad16-4ef9-4902-9c28-f630f405cf7b.sql
-- =====================================================================


GRANT EXECUTE ON FUNCTION public.has_role(UUID, UUID, public.app_role) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_tenant_member(UUID, UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_tenant_admin(UUID, UUID) TO authenticated;


-- =====================================================================

-- SOURCE MIGRATION: 20260708102607_a2feee88-17b2-4756-ac03-25ea6a398c4f.sql
-- =====================================================================


-- =====================================================
-- ENUMS
-- =====================================================
CREATE TYPE public.cash_session_status AS ENUM ('open', 'closed');
CREATE TYPE public.sale_status AS ENUM ('completed', 'refunded', 'void');
CREATE TYPE public.payment_method AS ENUM ('cash', 'card', 'transfer', 'mixed');

-- =====================================================
-- HELPER: user's branch (returns branch_id from user_roles for cashier scoping)
-- =====================================================
CREATE OR REPLACE FUNCTION public.user_branch_id(_user_id uuid, _tenant_id uuid)
RETURNS uuid
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path = public
AS $$
  SELECT branch_id FROM public.user_roles
  WHERE user_id = _user_id AND tenant_id = _tenant_id
  LIMIT 1;
$$;
GRANT EXECUTE ON FUNCTION public.user_branch_id(uuid, uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.can_access_branch(_user_id uuid, _tenant_id uuid, _branch_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.user_roles
    WHERE user_id = _user_id AND tenant_id = _tenant_id
      AND (role IN ('owner','manager','accountant') OR branch_id = _branch_id)
  );
$$;
GRANT EXECUTE ON FUNCTION public.can_access_branch(uuid, uuid, uuid) TO authenticated;

-- =====================================================
-- CASH SESSIONS
-- =====================================================
CREATE TABLE public.cash_sessions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id UUID NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  branch_id UUID NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  cashier_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  opening_balance NUMERIC(12,2) NOT NULL DEFAULT 0,
  closing_balance NUMERIC(12,2),
  expected_cash NUMERIC(12,2),
  cash_difference NUMERIC(12,2),
  status public.cash_session_status NOT NULL DEFAULT 'open',
  notes TEXT,
  opened_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  closed_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.cash_sessions TO authenticated;
GRANT ALL ON public.cash_sessions TO service_role;
ALTER TABLE public.cash_sessions ENABLE ROW LEVEL SECURITY;

CREATE TRIGGER trg_cash_sessions_updated_at
BEFORE UPDATE ON public.cash_sessions
FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE INDEX idx_cash_sessions_tenant ON public.cash_sessions(tenant_id);
CREATE INDEX idx_cash_sessions_cashier ON public.cash_sessions(cashier_id);
CREATE INDEX idx_cash_sessions_status ON public.cash_sessions(tenant_id, status) WHERE status = 'open';

-- Only ONE open session per cashier at a time
CREATE UNIQUE INDEX ux_cash_sessions_one_open_per_cashier
  ON public.cash_sessions(cashier_id) WHERE status = 'open';

-- Policies
CREATE POLICY "Members view sessions in accessible branches" ON public.cash_sessions
  FOR SELECT TO authenticated
  USING (public.can_access_branch(auth.uid(), tenant_id, branch_id));

CREATE POLICY "Cashier opens own session" ON public.cash_sessions
  FOR INSERT TO authenticated
  WITH CHECK (
    cashier_id = auth.uid()
    AND public.is_tenant_member(auth.uid(), tenant_id)
    AND public.can_access_branch(auth.uid(), tenant_id, branch_id)
  );

CREATE POLICY "Cashier closes own session" ON public.cash_sessions
  FOR UPDATE TO authenticated
  USING (cashier_id = auth.uid() OR public.is_tenant_admin(auth.uid(), tenant_id))
  WITH CHECK (cashier_id = auth.uid() OR public.is_tenant_admin(auth.uid(), tenant_id));

CREATE POLICY "Admins delete sessions" ON public.cash_sessions
  FOR DELETE TO authenticated
  USING (public.is_tenant_admin(auth.uid(), tenant_id));

-- =====================================================
-- SALES
-- =====================================================
CREATE TABLE public.sales (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id UUID NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  branch_id UUID NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  cashier_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  session_id UUID REFERENCES public.cash_sessions(id) ON DELETE SET NULL,
  invoice_no INTEGER NOT NULL,
  subtotal NUMERIC(12,2) NOT NULL DEFAULT 0,
  discount NUMERIC(12,2) NOT NULL DEFAULT 0,
  tax_amount NUMERIC(12,2) NOT NULL DEFAULT 0,
  total NUMERIC(12,2) NOT NULL DEFAULT 0,
  payment_method public.payment_method NOT NULL DEFAULT 'cash',
  status public.sale_status NOT NULL DEFAULT 'completed',
  notes TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (branch_id, invoice_no)
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.sales TO authenticated;
GRANT ALL ON public.sales TO service_role;
ALTER TABLE public.sales ENABLE ROW LEVEL SECURITY;

CREATE TRIGGER trg_sales_updated_at
BEFORE UPDATE ON public.sales
FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE INDEX idx_sales_tenant_created ON public.sales(tenant_id, created_at DESC);
CREATE INDEX idx_sales_branch_created ON public.sales(branch_id, created_at DESC);
CREATE INDEX idx_sales_cashier ON public.sales(cashier_id);
CREATE INDEX idx_sales_session ON public.sales(session_id);

-- Auto-assign invoice_no per branch
CREATE OR REPLACE FUNCTION public.assign_invoice_no()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  next_no INTEGER;
BEGIN
  IF NEW.invoice_no IS NULL OR NEW.invoice_no = 0 THEN
    SELECT COALESCE(MAX(invoice_no), 0) + 1
      INTO next_no
      FROM public.sales
      WHERE branch_id = NEW.branch_id;
    NEW.invoice_no := next_no;
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER trg_sales_invoice_no
BEFORE INSERT ON public.sales
FOR EACH ROW EXECUTE FUNCTION public.assign_invoice_no();

-- Policies
CREATE POLICY "Members view sales in accessible branches" ON public.sales
  FOR SELECT TO authenticated
  USING (public.can_access_branch(auth.uid(), tenant_id, branch_id));

CREATE POLICY "Cashiers create sales in own branch" ON public.sales
  FOR INSERT TO authenticated
  WITH CHECK (
    cashier_id = auth.uid()
    AND public.is_tenant_member(auth.uid(), tenant_id)
    AND public.can_access_branch(auth.uid(), tenant_id, branch_id)
  );

CREATE POLICY "Admins update/refund sales" ON public.sales
  FOR UPDATE TO authenticated
  USING (public.is_tenant_admin(auth.uid(), tenant_id))
  WITH CHECK (public.is_tenant_admin(auth.uid(), tenant_id));

CREATE POLICY "Admins delete sales" ON public.sales
  FOR DELETE TO authenticated
  USING (public.is_tenant_admin(auth.uid(), tenant_id));

-- =====================================================
-- SALE ITEMS
-- =====================================================
CREATE TABLE public.sale_items (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id UUID NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  sale_id UUID NOT NULL REFERENCES public.sales(id) ON DELETE CASCADE,
  product_id UUID REFERENCES public.products(id) ON DELETE SET NULL,
  product_name TEXT NOT NULL,
  quantity NUMERIC(12,3) NOT NULL CHECK (quantity > 0),
  unit_price NUMERIC(12,2) NOT NULL,
  discount NUMERIC(12,2) NOT NULL DEFAULT 0,
  tax_rate NUMERIC(5,2) NOT NULL DEFAULT 0,
  line_total NUMERIC(12,2) NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.sale_items TO authenticated;
GRANT ALL ON public.sale_items TO service_role;
ALTER TABLE public.sale_items ENABLE ROW LEVEL SECURITY;

CREATE INDEX idx_sale_items_sale ON public.sale_items(sale_id);
CREATE INDEX idx_sale_items_product ON public.sale_items(product_id);
CREATE INDEX idx_sale_items_tenant ON public.sale_items(tenant_id);

CREATE POLICY "Members view sale items via parent" ON public.sale_items
  FOR SELECT TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.sales s
      WHERE s.id = sale_items.sale_id
        AND public.can_access_branch(auth.uid(), s.tenant_id, s.branch_id)
    )
  );

CREATE POLICY "Cashiers insert sale items for own sale" ON public.sale_items
  FOR INSERT TO authenticated
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.sales s
      WHERE s.id = sale_items.sale_id
        AND s.cashier_id = auth.uid()
        AND s.tenant_id = sale_items.tenant_id
    )
  );

CREATE POLICY "Admins update sale items" ON public.sale_items
  FOR UPDATE TO authenticated
  USING (public.is_tenant_admin(auth.uid(), tenant_id))
  WITH CHECK (public.is_tenant_admin(auth.uid(), tenant_id));

CREATE POLICY "Admins delete sale items" ON public.sale_items
  FOR DELETE TO authenticated
  USING (public.is_tenant_admin(auth.uid(), tenant_id));

-- =====================================================
-- PAYMENTS
-- =====================================================
CREATE TABLE public.payments (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id UUID NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  sale_id UUID NOT NULL REFERENCES public.sales(id) ON DELETE CASCADE,
  method public.payment_method NOT NULL,
  amount NUMERIC(12,2) NOT NULL CHECK (amount >= 0),
  reference TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.payments TO authenticated;
GRANT ALL ON public.payments TO service_role;
ALTER TABLE public.payments ENABLE ROW LEVEL SECURITY;

CREATE INDEX idx_payments_sale ON public.payments(sale_id);
CREATE INDEX idx_payments_tenant ON public.payments(tenant_id);

CREATE POLICY "Members view payments via parent" ON public.payments
  FOR SELECT TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.sales s
      WHERE s.id = payments.sale_id
        AND public.can_access_branch(auth.uid(), s.tenant_id, s.branch_id)
    )
  );

CREATE POLICY "Cashiers insert payments for own sale" ON public.payments
  FOR INSERT TO authenticated
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.sales s
      WHERE s.id = payments.sale_id
        AND s.cashier_id = auth.uid()
        AND s.tenant_id = payments.tenant_id
    )
  );

CREATE POLICY "Admins manage payments" ON public.payments
  FOR ALL TO authenticated
  USING (public.is_tenant_admin(auth.uid(), tenant_id))
  WITH CHECK (public.is_tenant_admin(auth.uid(), tenant_id));


-- =====================================================================

-- SOURCE MIGRATION: 20260708102622_4a6a58b6-aaf2-4cc7-81c1-7ed10d9f7d49.sql
-- =====================================================================


REVOKE EXECUTE ON FUNCTION public.user_branch_id(uuid, uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.can_access_branch(uuid, uuid, uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.assign_invoice_no() FROM PUBLIC, anon, authenticated;


-- =====================================================================

-- SOURCE MIGRATION: 20260708103031_793d9cf8-044c-4a1c-b9c4-3552cfb05eb5.sql
-- =====================================================================


-- =====================================================
-- ENUMS
-- =====================================================
CREATE TYPE public.inventory_txn_type AS ENUM ('in', 'out', 'adjust', 'sale', 'refund');
CREATE TYPE public.purchase_status AS ENUM ('draft', 'received', 'cancelled');

-- =====================================================
-- SUPPLIERS
-- =====================================================
CREATE TABLE public.suppliers (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id UUID NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  phone TEXT,
  email TEXT,
  address TEXT,
  notes TEXT,
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.suppliers TO authenticated;
GRANT ALL ON public.suppliers TO service_role;
ALTER TABLE public.suppliers ENABLE ROW LEVEL SECURITY;
CREATE TRIGGER trg_suppliers_updated_at BEFORE UPDATE ON public.suppliers FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();
CREATE INDEX idx_suppliers_tenant ON public.suppliers(tenant_id);

CREATE POLICY "Members view suppliers" ON public.suppliers
  FOR SELECT TO authenticated USING (public.is_tenant_member(auth.uid(), tenant_id));
CREATE POLICY "Admins manage suppliers" ON public.suppliers
  FOR ALL TO authenticated
  USING (public.is_tenant_admin(auth.uid(), tenant_id))
  WITH CHECK (public.is_tenant_admin(auth.uid(), tenant_id));

-- =====================================================
-- INVENTORY (per-branch stock)
-- =====================================================
CREATE TABLE public.inventory (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id UUID NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  product_id UUID NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  branch_id UUID NOT NULL REFERENCES public.branches(id) ON DELETE CASCADE,
  quantity NUMERIC(14,3) NOT NULL DEFAULT 0,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (product_id, branch_id)
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.inventory TO authenticated;
GRANT ALL ON public.inventory TO service_role;
ALTER TABLE public.inventory ENABLE ROW LEVEL SECURITY;
CREATE INDEX idx_inventory_tenant ON public.inventory(tenant_id);
CREATE INDEX idx_inventory_branch ON public.inventory(branch_id);

CREATE POLICY "Members view inventory in accessible branches" ON public.inventory
  FOR SELECT TO authenticated
  USING (public.can_access_branch(auth.uid(), tenant_id, branch_id));

CREATE POLICY "Warehouse and admins manage inventory" ON public.inventory
  FOR ALL TO authenticated
  USING (
    public.is_tenant_admin(auth.uid(), tenant_id)
    OR (public.has_role(auth.uid(), tenant_id, 'warehouse') AND public.can_access_branch(auth.uid(), tenant_id, branch_id))
  )
  WITH CHECK (
    public.is_tenant_admin(auth.uid(), tenant_id)
    OR (public.has_role(auth.uid(), tenant_id, 'warehouse') AND public.can_access_branch(auth.uid(), tenant_id, branch_id))
  );

-- =====================================================
-- INVENTORY TRANSACTIONS
-- =====================================================
CREATE TABLE public.inventory_transactions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id UUID NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  product_id UUID NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  branch_id UUID NOT NULL REFERENCES public.branches(id) ON DELETE CASCADE,
  user_id UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  txn_type public.inventory_txn_type NOT NULL,
  quantity NUMERIC(14,3) NOT NULL,
  reference_type TEXT,
  reference_id UUID,
  reason TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.inventory_transactions TO authenticated;
GRANT ALL ON public.inventory_transactions TO service_role;
ALTER TABLE public.inventory_transactions ENABLE ROW LEVEL SECURITY;
CREATE INDEX idx_inv_txn_tenant ON public.inventory_transactions(tenant_id, created_at DESC);
CREATE INDEX idx_inv_txn_product ON public.inventory_transactions(product_id);
CREATE INDEX idx_inv_txn_branch ON public.inventory_transactions(branch_id);

CREATE POLICY "Members view txns in accessible branches" ON public.inventory_transactions
  FOR SELECT TO authenticated
  USING (public.can_access_branch(auth.uid(), tenant_id, branch_id));

CREATE POLICY "Warehouse and admins insert manual adjustments" ON public.inventory_transactions
  FOR INSERT TO authenticated
  WITH CHECK (
    public.is_tenant_member(auth.uid(), tenant_id)
    AND (
      public.is_tenant_admin(auth.uid(), tenant_id)
      OR (public.has_role(auth.uid(), tenant_id, 'warehouse') AND public.can_access_branch(auth.uid(), tenant_id, branch_id))
    )
  );

-- =====================================================
-- PURCHASES
-- =====================================================
CREATE TABLE public.purchases (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id UUID NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  branch_id UUID NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  supplier_id UUID REFERENCES public.suppliers(id) ON DELETE SET NULL,
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  reference TEXT,
  total NUMERIC(12,2) NOT NULL DEFAULT 0,
  notes TEXT,
  status public.purchase_status NOT NULL DEFAULT 'received',
  received_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.purchases TO authenticated;
GRANT ALL ON public.purchases TO service_role;
ALTER TABLE public.purchases ENABLE ROW LEVEL SECURITY;
CREATE TRIGGER trg_purchases_updated_at BEFORE UPDATE ON public.purchases FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();
CREATE INDEX idx_purchases_tenant ON public.purchases(tenant_id, created_at DESC);

CREATE POLICY "Members view purchases in accessible branches" ON public.purchases
  FOR SELECT TO authenticated
  USING (public.can_access_branch(auth.uid(), tenant_id, branch_id));

CREATE POLICY "Warehouse and admins create purchases" ON public.purchases
  FOR INSERT TO authenticated
  WITH CHECK (
    user_id = auth.uid()
    AND public.is_tenant_member(auth.uid(), tenant_id)
    AND (
      public.is_tenant_admin(auth.uid(), tenant_id)
      OR (public.has_role(auth.uid(), tenant_id, 'warehouse') AND public.can_access_branch(auth.uid(), tenant_id, branch_id))
    )
  );

CREATE POLICY "Admins update/delete purchases" ON public.purchases
  FOR UPDATE TO authenticated
  USING (public.is_tenant_admin(auth.uid(), tenant_id))
  WITH CHECK (public.is_tenant_admin(auth.uid(), tenant_id));
CREATE POLICY "Admins delete purchases" ON public.purchases
  FOR DELETE TO authenticated
  USING (public.is_tenant_admin(auth.uid(), tenant_id));

-- =====================================================
-- PURCHASE ITEMS
-- =====================================================
CREATE TABLE public.purchase_items (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id UUID NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  purchase_id UUID NOT NULL REFERENCES public.purchases(id) ON DELETE CASCADE,
  product_id UUID NOT NULL REFERENCES public.products(id) ON DELETE RESTRICT,
  quantity NUMERIC(14,3) NOT NULL CHECK (quantity > 0),
  cost_price NUMERIC(12,2) NOT NULL DEFAULT 0,
  line_total NUMERIC(12,2) NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.purchase_items TO authenticated;
GRANT ALL ON public.purchase_items TO service_role;
ALTER TABLE public.purchase_items ENABLE ROW LEVEL SECURITY;
CREATE INDEX idx_purchase_items_purchase ON public.purchase_items(purchase_id);
CREATE INDEX idx_purchase_items_tenant ON public.purchase_items(tenant_id);

CREATE POLICY "Members view purchase items via parent" ON public.purchase_items
  FOR SELECT TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.purchases p
      WHERE p.id = purchase_items.purchase_id
        AND public.can_access_branch(auth.uid(), p.tenant_id, p.branch_id)
    )
  );

CREATE POLICY "Users insert items on their own purchase" ON public.purchase_items
  FOR INSERT TO authenticated
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.purchases p
      WHERE p.id = purchase_items.purchase_id
        AND p.tenant_id = purchase_items.tenant_id
        AND (p.user_id = auth.uid() OR public.is_tenant_admin(auth.uid(), p.tenant_id))
    )
  );

CREATE POLICY "Admins manage purchase items" ON public.purchase_items
  FOR UPDATE TO authenticated
  USING (public.is_tenant_admin(auth.uid(), tenant_id))
  WITH CHECK (public.is_tenant_admin(auth.uid(), tenant_id));
CREATE POLICY "Admins delete purchase items" ON public.purchase_items
  FOR DELETE TO authenticated
  USING (public.is_tenant_admin(auth.uid(), tenant_id));

-- =====================================================
-- STOCK ADJUSTMENT LOGIC
-- =====================================================
CREATE OR REPLACE FUNCTION public.apply_stock_change(
  _tenant_id uuid, _product_id uuid, _branch_id uuid, _delta numeric
) RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  INSERT INTO public.inventory (tenant_id, product_id, branch_id, quantity, updated_at)
  VALUES (_tenant_id, _product_id, _branch_id, _delta, now())
  ON CONFLICT (product_id, branch_id) DO UPDATE
  SET quantity = public.inventory.quantity + EXCLUDED.quantity,
      updated_at = now();
END;
$$;
REVOKE EXECUTE ON FUNCTION public.apply_stock_change(uuid, uuid, uuid, numeric) FROM PUBLIC, anon, authenticated;

-- Purchase item INSERT → +stock, +txn 'in'
CREATE OR REPLACE FUNCTION public.on_purchase_item_insert()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_branch_id uuid;
  v_user_id uuid;
BEGIN
  SELECT branch_id, user_id INTO v_branch_id, v_user_id FROM public.purchases WHERE id = NEW.purchase_id;

  PERFORM public.apply_stock_change(NEW.tenant_id, NEW.product_id, v_branch_id, NEW.quantity);

  INSERT INTO public.inventory_transactions
    (tenant_id, product_id, branch_id, user_id, txn_type, quantity, reference_type, reference_id, reason)
  VALUES
    (NEW.tenant_id, NEW.product_id, v_branch_id, v_user_id, 'in', NEW.quantity, 'purchase', NEW.purchase_id, 'دخول من مورد');

  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.on_purchase_item_insert() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER trg_purchase_item_stock
AFTER INSERT ON public.purchase_items
FOR EACH ROW EXECUTE FUNCTION public.on_purchase_item_insert();

-- Sale item INSERT → -stock, +txn 'sale'
CREATE OR REPLACE FUNCTION public.on_sale_item_insert()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_branch_id uuid;
  v_cashier_id uuid;
BEGIN
  IF NEW.product_id IS NULL THEN
    RETURN NEW;
  END IF;

  SELECT branch_id, cashier_id INTO v_branch_id, v_cashier_id FROM public.sales WHERE id = NEW.sale_id;

  PERFORM public.apply_stock_change(NEW.tenant_id, NEW.product_id, v_branch_id, -NEW.quantity);

  INSERT INTO public.inventory_transactions
    (tenant_id, product_id, branch_id, user_id, txn_type, quantity, reference_type, reference_id, reason)
  VALUES
    (NEW.tenant_id, NEW.product_id, v_branch_id, v_cashier_id, 'sale', -NEW.quantity, 'sale', NEW.sale_id, 'خصم بيع');

  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.on_sale_item_insert() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER trg_sale_item_stock
AFTER INSERT ON public.sale_items
FOR EACH ROW EXECUTE FUNCTION public.on_sale_item_insert();


-- =====================================================================

-- SOURCE MIGRATION: 20260708103319_4726725b-f908-4f4d-b4a9-483be8635d1c.sql
-- =====================================================================


CREATE TABLE public.expense_categories (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id UUID NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  icon TEXT,
  color TEXT,
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (tenant_id, name)
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.expense_categories TO authenticated;
GRANT ALL ON public.expense_categories TO service_role;
ALTER TABLE public.expense_categories ENABLE ROW LEVEL SECURITY;
CREATE TRIGGER trg_expense_cat_updated_at BEFORE UPDATE ON public.expense_categories FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();
CREATE INDEX idx_expense_cat_tenant ON public.expense_categories(tenant_id);

-- Only accountant/owner/manager see expenses
CREATE OR REPLACE FUNCTION public.can_manage_expenses(_user_id uuid, _tenant_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.user_roles
    WHERE user_id = _user_id AND tenant_id = _tenant_id
      AND role IN ('owner','manager','accountant')
  );
$$;
REVOKE EXECUTE ON FUNCTION public.can_manage_expenses(uuid, uuid) FROM PUBLIC, anon;

CREATE POLICY "Managers view expense categories" ON public.expense_categories
  FOR SELECT TO authenticated USING (public.can_manage_expenses(auth.uid(), tenant_id));
CREATE POLICY "Admins manage expense categories" ON public.expense_categories
  FOR ALL TO authenticated
  USING (public.is_tenant_admin(auth.uid(), tenant_id))
  WITH CHECK (public.is_tenant_admin(auth.uid(), tenant_id));

CREATE TABLE public.expenses (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id UUID NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  branch_id UUID REFERENCES public.branches(id) ON DELETE SET NULL,
  category_id UUID REFERENCES public.expense_categories(id) ON DELETE SET NULL,
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  amount NUMERIC(12,2) NOT NULL CHECK (amount >= 0),
  description TEXT,
  attachment_url TEXT,
  paid_at DATE NOT NULL DEFAULT CURRENT_DATE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.expenses TO authenticated;
GRANT ALL ON public.expenses TO service_role;
ALTER TABLE public.expenses ENABLE ROW LEVEL SECURITY;
CREATE TRIGGER trg_expenses_updated_at BEFORE UPDATE ON public.expenses FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();
CREATE INDEX idx_expenses_tenant_paid ON public.expenses(tenant_id, paid_at DESC);

CREATE POLICY "Managers view expenses" ON public.expenses
  FOR SELECT TO authenticated USING (public.can_manage_expenses(auth.uid(), tenant_id));
CREATE POLICY "Managers create expenses" ON public.expenses
  FOR INSERT TO authenticated
  WITH CHECK (
    user_id = auth.uid()
    AND public.can_manage_expenses(auth.uid(), tenant_id)
  );
CREATE POLICY "Managers update expenses" ON public.expenses
  FOR UPDATE TO authenticated
  USING (public.can_manage_expenses(auth.uid(), tenant_id))
  WITH CHECK (public.can_manage_expenses(auth.uid(), tenant_id));
CREATE POLICY "Admins delete expenses" ON public.expenses
  FOR DELETE TO authenticated
  USING (public.is_tenant_admin(auth.uid(), tenant_id));


-- =====================================================================

-- SOURCE MIGRATION: 20260708114937_16c34a95-ccdb-437c-a98a-430f2b57fed2.sql
-- =====================================================================


-- 1) Fix privilege escalation on user_roles bootstrap policy
DROP POLICY IF EXISTS "User bootstraps own owner role" ON public.user_roles;
CREATE POLICY "User bootstraps own owner role"
  ON public.user_roles
  FOR INSERT
  TO authenticated
  WITH CHECK (
    user_id = auth.uid()
    AND role = 'owner'::app_role
    AND EXISTS (
      SELECT 1 FROM public.tenants t
      WHERE t.id = user_roles.tenant_id
        AND t.owner_id = auth.uid()
    )
    AND NOT EXISTS (
      SELECT 1 FROM public.user_roles ur
      WHERE ur.tenant_id = user_roles.tenant_id
        AND ur.role = 'owner'::app_role
        AND ur.user_id <> auth.uid()
    )
  );

-- 2) Revoke EXECUTE from PUBLIC and anon on all SECURITY DEFINER functions
REVOKE EXECUTE ON FUNCTION public.has_role(uuid, uuid, app_role) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.is_tenant_admin(uuid, uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.is_tenant_member(uuid, uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.can_access_branch(uuid, uuid, uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.can_manage_expenses(uuid, uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.user_branch_id(uuid, uuid) FROM PUBLIC, anon;

-- Ensure authenticated retains EXECUTE (needed inside RLS policy evaluation)
GRANT EXECUTE ON FUNCTION public.has_role(uuid, uuid, app_role) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_tenant_admin(uuid, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_tenant_member(uuid, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_access_branch(uuid, uuid, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_manage_expenses(uuid, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.user_branch_id(uuid, uuid) TO authenticated;

-- 3) Trigger-only functions: revoke EXECUTE from everyone except owner/service_role.
-- Triggers execute under table-owner privileges regardless of client grants.
REVOKE EXECUTE ON FUNCTION public.apply_stock_change(uuid, uuid, uuid, numeric) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.assign_invoice_no() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.handle_new_user() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.on_purchase_item_insert() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.on_sale_item_insert() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.set_updated_at() FROM PUBLIC, anon, authenticated;


-- =====================================================================

-- SOURCE MIGRATION: 20260708115005_d3758a2a-cb16-420a-8b5b-434296fffdee.sql
-- =====================================================================


-- Create an internal schema that is NOT exposed by the Data API
CREATE SCHEMA IF NOT EXISTS private;

-- Allow authenticated to use the schema (needed so RLS can call the functions)
GRANT USAGE ON SCHEMA private TO authenticated, service_role;

-- Move RLS helper functions out of the exposed 'public' schema.
-- Policies reference functions by OID, so they follow the function automatically.
ALTER FUNCTION public.has_role(uuid, uuid, app_role) SET SCHEMA private;
ALTER FUNCTION public.is_tenant_admin(uuid, uuid) SET SCHEMA private;
ALTER FUNCTION public.is_tenant_member(uuid, uuid) SET SCHEMA private;
ALTER FUNCTION public.can_access_branch(uuid, uuid, uuid) SET SCHEMA private;
ALTER FUNCTION public.can_manage_expenses(uuid, uuid) SET SCHEMA private;
ALTER FUNCTION public.user_branch_id(uuid, uuid) SET SCHEMA private;

-- Keep search_path clean now that they live in a different schema
ALTER FUNCTION private.has_role(uuid, uuid, app_role) SET search_path = public, private;
ALTER FUNCTION private.is_tenant_admin(uuid, uuid) SET search_path = public, private;
ALTER FUNCTION private.is_tenant_member(uuid, uuid) SET search_path = public, private;
ALTER FUNCTION private.can_access_branch(uuid, uuid, uuid) SET search_path = public, private;
ALTER FUNCTION private.can_manage_expenses(uuid, uuid) SET search_path = public, private;
ALTER FUNCTION private.user_branch_id(uuid, uuid) SET search_path = public, private;

-- Ensure only the roles that need it can execute
REVOKE EXECUTE ON FUNCTION private.has_role(uuid, uuid, app_role) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION private.is_tenant_admin(uuid, uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION private.is_tenant_member(uuid, uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION private.can_access_branch(uuid, uuid, uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION private.can_manage_expenses(uuid, uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION private.user_branch_id(uuid, uuid) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION private.has_role(uuid, uuid, app_role) TO authenticated;
GRANT EXECUTE ON FUNCTION private.is_tenant_admin(uuid, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION private.is_tenant_member(uuid, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION private.can_access_branch(uuid, uuid, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION private.can_manage_expenses(uuid, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION private.user_branch_id(uuid, uuid) TO authenticated;


-- =====================================================================

-- SOURCE MIGRATION: 20260708121532_63109e4a-4999-48fa-ba26-c9c6968a0477.sql
-- =====================================================================

ALTER TYPE public.app_role ADD VALUE IF NOT EXISTS 'kitchen';

-- =====================================================================

-- SOURCE MIGRATION: 20260708121621_9e9eb7c7-2705-4c85-9804-140bbf71e04d.sql
-- =====================================================================


-- 1. Super Owners table
CREATE TABLE IF NOT EXISTS public.super_owners (
  user_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  granted_at timestamptz NOT NULL DEFAULT now(),
  granted_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  notes text
);
GRANT SELECT ON public.super_owners TO authenticated;
GRANT ALL ON public.super_owners TO service_role;
ALTER TABLE public.super_owners ENABLE ROW LEVEL SECURITY;

CREATE OR REPLACE FUNCTION public.is_super_owner(_user_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT EXISTS (SELECT 1 FROM public.super_owners WHERE user_id = _user_id);
$$;
REVOKE EXECUTE ON FUNCTION public.is_super_owner(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_super_owner(uuid) TO authenticated, service_role;

CREATE POLICY "View super owners" ON public.super_owners
  FOR SELECT TO authenticated USING (true);
CREATE POLICY "Grant super owner" ON public.super_owners
  FOR INSERT TO authenticated WITH CHECK (public.is_super_owner(auth.uid()));
CREATE POLICY "Revoke super owner" ON public.super_owners
  FOR DELETE TO authenticated
  USING (public.is_super_owner(auth.uid()) AND user_id <> auth.uid());

-- 2. Permissions catalog
CREATE TABLE IF NOT EXISTS public.permissions (
  key text PRIMARY KEY,
  label_ar text NOT NULL,
  label_en text NOT NULL,
  category text NOT NULL,
  description text
);
GRANT SELECT ON public.permissions TO authenticated;
GRANT ALL ON public.permissions TO service_role;
ALTER TABLE public.permissions ENABLE ROW LEVEL SECURITY;
CREATE POLICY "View permissions" ON public.permissions
  FOR SELECT TO authenticated USING (true);

-- 3. Custom roles
CREATE TABLE IF NOT EXISTS public.custom_roles (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id uuid NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  name text NOT NULL,
  description text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (tenant_id, name)
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.custom_roles TO authenticated;
GRANT ALL ON public.custom_roles TO service_role;
ALTER TABLE public.custom_roles ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Members view custom roles" ON public.custom_roles
  FOR SELECT TO authenticated
  USING (private.is_tenant_member(auth.uid(), tenant_id) OR public.is_super_owner(auth.uid()));
CREATE POLICY "Owners manage custom roles" ON public.custom_roles
  FOR ALL TO authenticated
  USING (private.has_role(auth.uid(), tenant_id, 'owner') OR public.is_super_owner(auth.uid()))
  WITH CHECK (private.has_role(auth.uid(), tenant_id, 'owner') OR public.is_super_owner(auth.uid()));
CREATE TRIGGER trg_custom_roles_updated_at
  BEFORE UPDATE ON public.custom_roles FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- 4. Role Permissions
CREATE TABLE IF NOT EXISTS public.role_permissions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id uuid REFERENCES public.tenants(id) ON DELETE CASCADE,
  role_kind text NOT NULL CHECK (role_kind IN ('builtin','custom')),
  builtin_role app_role,
  custom_role_id uuid REFERENCES public.custom_roles(id) ON DELETE CASCADE,
  permission_key text NOT NULL REFERENCES public.permissions(key) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (
    (role_kind='builtin' AND builtin_role IS NOT NULL AND custom_role_id IS NULL) OR
    (role_kind='custom'  AND custom_role_id IS NOT NULL AND builtin_role IS NULL)
  )
);
CREATE UNIQUE INDEX IF NOT EXISTS role_permissions_builtin_uk
  ON public.role_permissions (COALESCE(tenant_id,'00000000-0000-0000-0000-000000000000'::uuid), builtin_role, permission_key)
  WHERE role_kind = 'builtin';
CREATE UNIQUE INDEX IF NOT EXISTS role_permissions_custom_uk
  ON public.role_permissions (tenant_id, custom_role_id, permission_key)
  WHERE role_kind = 'custom';

GRANT SELECT, INSERT, DELETE ON public.role_permissions TO authenticated;
GRANT ALL ON public.role_permissions TO service_role;
ALTER TABLE public.role_permissions ENABLE ROW LEVEL SECURITY;
CREATE POLICY "View role permissions" ON public.role_permissions
  FOR SELECT TO authenticated USING (true);
CREATE POLICY "Insert role permissions" ON public.role_permissions
  FOR INSERT TO authenticated WITH CHECK (
    public.is_super_owner(auth.uid()) OR
    (tenant_id IS NOT NULL AND private.has_role(auth.uid(), tenant_id, 'owner'))
  );
CREATE POLICY "Delete role permissions" ON public.role_permissions
  FOR DELETE TO authenticated USING (
    public.is_super_owner(auth.uid()) OR
    (tenant_id IS NOT NULL AND private.has_role(auth.uid(), tenant_id, 'owner'))
  );

-- 5. has_permission function
CREATE OR REPLACE FUNCTION public.has_permission(_user_id uuid, _tenant_id uuid, _permission_key text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT
    public.is_super_owner(_user_id) OR
    EXISTS (
      SELECT 1 FROM public.user_roles ur
      JOIN public.role_permissions rp
        ON rp.builtin_role = ur.role AND rp.role_kind = 'builtin'
       AND (rp.tenant_id = _tenant_id OR rp.tenant_id IS NULL)
      WHERE ur.user_id = _user_id AND ur.tenant_id = _tenant_id
        AND rp.permission_key = _permission_key
    );
$$;
REVOKE EXECUTE ON FUNCTION public.has_permission(uuid,uuid,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.has_permission(uuid,uuid,text) TO authenticated, service_role;

-- 6. Super owner extended policies on core tables
CREATE POLICY "Super owner all roles" ON public.user_roles
  FOR ALL TO authenticated
  USING (public.is_super_owner(auth.uid()))
  WITH CHECK (public.is_super_owner(auth.uid()));

CREATE POLICY "Super owner view tenants" ON public.tenants
  FOR SELECT TO authenticated USING (public.is_super_owner(auth.uid()));
CREATE POLICY "Super owner update tenants" ON public.tenants
  FOR UPDATE TO authenticated
  USING (public.is_super_owner(auth.uid()))
  WITH CHECK (public.is_super_owner(auth.uid()));

CREATE POLICY "Super owner view profiles" ON public.profiles
  FOR SELECT TO authenticated USING (public.is_super_owner(auth.uid()));
CREATE POLICY "Super owner update profiles" ON public.profiles
  FOR UPDATE TO authenticated
  USING (public.is_super_owner(auth.uid()))
  WITH CHECK (public.is_super_owner(auth.uid()));

-- 7. Seed permissions
INSERT INTO public.permissions (key, label_ar, label_en, category) VALUES
  ('branches.view','عرض الفروع','View branches','branches'),
  ('branches.manage','إدارة الفروع','Manage branches','branches'),
  ('users.view','عرض المستخدمين','View users','users'),
  ('users.manage','إدارة المستخدمين','Manage users','users'),
  ('users.change_password','تغيير كلمات المرور','Change passwords','users'),
  ('products.view','عرض المنتجات','View products','catalog'),
  ('products.manage','إدارة المنتجات','Manage products','catalog'),
  ('categories.manage','إدارة الأقسام','Manage categories','catalog'),
  ('pos.use','استخدام نقطة البيع','Use POS','sales'),
  ('sales.view','عرض الفواتير','View sales','sales'),
  ('sales.refund','استرجاع فاتورة','Refund sales','sales'),
  ('cash.open_close','فتح/إغلاق الصندوق','Open/close cash','sales'),
  ('inventory.view','عرض المخزون','View inventory','inventory'),
  ('inventory.adjust','تعديل المخزون','Adjust inventory','inventory'),
  ('suppliers.manage','إدارة الموردين','Manage suppliers','inventory'),
  ('purchases.manage','إدارة المشتريات','Manage purchases','inventory'),
  ('customers.manage','إدارة العملاء','Manage customers','crm'),
  ('expenses.view','عرض المصروفات','View expenses','finance'),
  ('expenses.manage','إدارة المصروفات','Manage expenses','finance'),
  ('reports.view','عرض التقارير','View reports','reports'),
  ('reports.export','تصدير التقارير','Export reports','reports'),
  ('audit.view','عرض سجل العمليات','View audit log','system'),
  ('kitchen.view','عرض طلبات المطبخ','View kitchen','operations'),
  ('waiter.orders','إدارة طلبات النادل','Manage waiter orders','operations')
ON CONFLICT (key) DO NOTHING;

-- 8. Seed default role -> permissions (global defaults with tenant_id NULL)
INSERT INTO public.role_permissions (tenant_id, role_kind, builtin_role, permission_key)
SELECT NULL, 'builtin', 'owner'::app_role, key FROM public.permissions
ON CONFLICT DO NOTHING;

INSERT INTO public.role_permissions (tenant_id, role_kind, builtin_role, permission_key)
SELECT NULL, 'builtin', 'manager'::app_role, key FROM public.permissions
WHERE key NOT IN ('users.change_password','audit.view')
ON CONFLICT DO NOTHING;

INSERT INTO public.role_permissions (tenant_id, role_kind, builtin_role, permission_key) VALUES
  (NULL,'builtin','cashier','pos.use'),
  (NULL,'builtin','cashier','sales.view'),
  (NULL,'builtin','cashier','cash.open_close'),
  (NULL,'builtin','cashier','products.view'),
  (NULL,'builtin','cashier','customers.manage'),
  (NULL,'builtin','accountant','sales.view'),
  (NULL,'builtin','accountant','expenses.view'),
  (NULL,'builtin','accountant','expenses.manage'),
  (NULL,'builtin','accountant','reports.view'),
  (NULL,'builtin','accountant','reports.export'),
  (NULL,'builtin','accountant','inventory.view'),
  (NULL,'builtin','warehouse','inventory.view'),
  (NULL,'builtin','warehouse','inventory.adjust'),
  (NULL,'builtin','warehouse','suppliers.manage'),
  (NULL,'builtin','warehouse','purchases.manage'),
  (NULL,'builtin','warehouse','products.view'),
  (NULL,'builtin','waiter','waiter.orders'),
  (NULL,'builtin','waiter','products.view'),
  (NULL,'builtin','waiter','customers.manage'),
  (NULL,'builtin','kitchen','kitchen.view')
ON CONFLICT DO NOTHING;


-- =====================================================================

-- SOURCE MIGRATION: 20260708122804_4488bafc-2277-466d-8627-9a82d5e82e32.sql
-- =====================================================================

-- Extend profiles table with new fields
ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS username text,
  ADD COLUMN IF NOT EXISTS is_active boolean NOT NULL DEFAULT true,
  ADD COLUMN IF NOT EXISTS last_login_at timestamptz;

-- Unique username (case-insensitive) when set
CREATE UNIQUE INDEX IF NOT EXISTS profiles_username_unique
  ON public.profiles (lower(username))
  WHERE username IS NOT NULL;

-- Super owner sees/edits everything
DROP POLICY IF EXISTS "super_owner_all_profiles" ON public.profiles;
CREATE POLICY "super_owner_all_profiles"
  ON public.profiles
  FOR ALL
  TO authenticated
  USING (public.is_super_owner(auth.uid()))
  WITH CHECK (public.is_super_owner(auth.uid()));

-- Tenant owner/manager: read & update profiles of users in same tenant
DROP POLICY IF EXISTS "tenant_admin_read_profiles" ON public.profiles;
CREATE POLICY "tenant_admin_read_profiles"
  ON public.profiles
  FOR SELECT
  TO authenticated
  USING (
    tenant_id IS NOT NULL AND EXISTS (
      SELECT 1 FROM public.user_roles ur
      WHERE ur.user_id = auth.uid()
        AND ur.tenant_id = public.profiles.tenant_id
        AND ur.role IN ('owner','manager')
    )
  );

DROP POLICY IF EXISTS "tenant_admin_update_profiles" ON public.profiles;
CREATE POLICY "tenant_admin_update_profiles"
  ON public.profiles
  FOR UPDATE
  TO authenticated
  USING (
    tenant_id IS NOT NULL AND EXISTS (
      SELECT 1 FROM public.user_roles ur
      WHERE ur.user_id = auth.uid()
        AND ur.tenant_id = public.profiles.tenant_id
        AND ur.role IN ('owner','manager')
    )
  )
  WITH CHECK (
    tenant_id IS NOT NULL AND EXISTS (
      SELECT 1 FROM public.user_roles ur
      WHERE ur.user_id = auth.uid()
        AND ur.tenant_id = public.profiles.tenant_id
        AND ur.role IN ('owner','manager')
    )
  );

-- Function to update last_login_at (callable via RPC by authenticated user for themselves)
CREATE OR REPLACE FUNCTION public.touch_last_login()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  UPDATE public.profiles SET last_login_at = now() WHERE id = auth.uid();
END;
$$;

GRANT EXECUTE ON FUNCTION public.touch_last_login() TO authenticated;

-- =====================================================================

-- SOURCE MIGRATION: 20260708132855_24cda317-e651-4e4d-96e6-aa91149d44c8.sql
-- =====================================================================


-- Phase 3: Catalog extensions + customers table

-- BRANCHES
ALTER TABLE public.branches
  ADD COLUMN IF NOT EXISTS image_url text,
  ADD COLUMN IF NOT EXISTS description text,
  ADD COLUMN IF NOT EXISTS working_hours jsonb,
  ADD COLUMN IF NOT EXISTS manager_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL;

-- CATEGORIES
ALTER TABLE public.categories
  ADD COLUMN IF NOT EXISTS image_url text,
  ADD COLUMN IF NOT EXISTS description text,
  ADD COLUMN IF NOT EXISTS is_active boolean NOT NULL DEFAULT true;

-- PRODUCTS
ALTER TABLE public.products
  ADD COLUMN IF NOT EXISTS description text,
  ADD COLUMN IF NOT EXISTS barcode text,
  ADD COLUMN IF NOT EXISTS discount numeric NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS gallery_urls text[] NOT NULL DEFAULT '{}',
  ADD COLUMN IF NOT EXISTS ingredients text[] NOT NULL DEFAULT '{}',
  ADD COLUMN IF NOT EXISTS size text,
  ADD COLUMN IF NOT EXISTS addons jsonb;

-- SUPPLIERS
ALTER TABLE public.suppliers
  ADD COLUMN IF NOT EXISTS logo_url text;

-- CUSTOMERS
CREATE TABLE IF NOT EXISTS public.customers (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id uuid NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  name text NOT NULL,
  phone text,
  email text,
  avatar_url text,
  address text,
  notes text,
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

GRANT SELECT, INSERT, UPDATE, DELETE ON public.customers TO authenticated;
GRANT ALL ON public.customers TO service_role;

ALTER TABLE public.customers ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Tenant members view customers" ON public.customers;
CREATE POLICY "Tenant members view customers" ON public.customers
  FOR SELECT TO authenticated
  USING (private.is_tenant_member(auth.uid(), tenant_id));

DROP POLICY IF EXISTS "Tenant admins manage customers" ON public.customers;
CREATE POLICY "Tenant admins manage customers" ON public.customers
  FOR ALL TO authenticated
  USING (private.is_tenant_admin(auth.uid(), tenant_id))
  WITH CHECK (private.is_tenant_admin(auth.uid(), tenant_id));

DROP TRIGGER IF EXISTS trg_customers_updated ON public.customers;
CREATE TRIGGER trg_customers_updated
  BEFORE UPDATE ON public.customers
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE INDEX IF NOT EXISTS idx_customers_tenant ON public.customers(tenant_id);
CREATE INDEX IF NOT EXISTS idx_customers_phone ON public.customers(phone);


-- =====================================================================

-- SOURCE MIGRATION: 20260708141902_50aeceea-6624-4c01-9c18-59b23a39f358.sql
-- =====================================================================


-- Audit logs table
CREATE TABLE public.audit_logs (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id UUID,
  user_id UUID,
  action TEXT NOT NULL, -- INSERT | UPDATE | DELETE
  entity_type TEXT NOT NULL,
  entity_id TEXT,
  changes JSONB,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX idx_audit_logs_tenant ON public.audit_logs(tenant_id, created_at DESC);
CREATE INDEX idx_audit_logs_entity ON public.audit_logs(entity_type, entity_id);
CREATE INDEX idx_audit_logs_user ON public.audit_logs(user_id);

GRANT SELECT, INSERT ON public.audit_logs TO authenticated;
GRANT ALL ON public.audit_logs TO service_role;

ALTER TABLE public.audit_logs ENABLE ROW LEVEL SECURITY;

CREATE POLICY "audit_logs_select" ON public.audit_logs
FOR SELECT TO authenticated
USING (
  public.is_super_owner(auth.uid())
  OR EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id = auth.uid()
      AND ur.tenant_id = audit_logs.tenant_id
      AND ur.role IN ('owner','manager')
  )
);

CREATE POLICY "audit_logs_insert" ON public.audit_logs
FOR INSERT TO authenticated WITH CHECK (true);

-- Generic trigger fn
CREATE OR REPLACE FUNCTION public.log_audit_change()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_tenant UUID;
  v_entity_id TEXT;
  v_changes JSONB;
  v_user UUID := auth.uid();
BEGIN
  IF TG_OP = 'DELETE' THEN
    v_tenant := (to_jsonb(OLD)->>'tenant_id')::UUID;
    v_entity_id := (to_jsonb(OLD)->>'id');
    v_changes := jsonb_build_object('before', to_jsonb(OLD));
  ELSIF TG_OP = 'INSERT' THEN
    v_tenant := (to_jsonb(NEW)->>'tenant_id')::UUID;
    v_entity_id := (to_jsonb(NEW)->>'id');
    v_changes := jsonb_build_object('after', to_jsonb(NEW));
  ELSE
    v_tenant := (to_jsonb(NEW)->>'tenant_id')::UUID;
    v_entity_id := (to_jsonb(NEW)->>'id');
    v_changes := jsonb_build_object('before', to_jsonb(OLD), 'after', to_jsonb(NEW));
  END IF;

  INSERT INTO public.audit_logs(tenant_id, user_id, action, entity_type, entity_id, changes)
  VALUES (v_tenant, v_user, TG_OP, TG_TABLE_NAME, v_entity_id, v_changes);

  RETURN COALESCE(NEW, OLD);
END;
$$;

-- Attach triggers to sensitive tables
DO $$
DECLARE
  t TEXT;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'products','branches','categories','suppliers','customers',
    'expenses','purchases','sales','user_roles','tenants'
  ]
  LOOP
    EXECUTE format('DROP TRIGGER IF EXISTS trg_audit_%1$s ON public.%1$s', t);
    EXECUTE format(
      'CREATE TRIGGER trg_audit_%1$s
       AFTER INSERT OR UPDATE OR DELETE ON public.%1$s
       FOR EACH ROW EXECUTE FUNCTION public.log_audit_change()', t);
  END LOOP;
END $$;


-- =====================================================================

-- SOURCE MIGRATION: 20260708142949_ceaaa981-625e-4dcc-a9ae-70db885a420d.sql
-- =====================================================================


-- 1. hired_by tracking
ALTER TABLE public.user_roles ADD COLUMN IF NOT EXISTS hired_by uuid;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS hired_by uuid;

-- 2. user_permission_overrides
CREATE TABLE IF NOT EXISTS public.user_permission_overrides (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id UUID NOT NULL,
  user_id UUID NOT NULL,
  permission_key TEXT NOT NULL,
  granted BOOLEAN NOT NULL DEFAULT true,
  granted_by UUID,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (tenant_id, user_id, permission_key)
);

CREATE INDEX IF NOT EXISTS idx_upo_tenant_user ON public.user_permission_overrides(tenant_id, user_id);

GRANT SELECT, INSERT, UPDATE, DELETE ON public.user_permission_overrides TO authenticated;
GRANT ALL ON public.user_permission_overrides TO service_role;
ALTER TABLE public.user_permission_overrides ENABLE ROW LEVEL SECURITY;

-- Helper: does _user_id have any of these roles in _tenant_id?
CREATE OR REPLACE FUNCTION public.user_has_role_in_tenant(_user_id uuid, _tenant_id uuid, _roles text[])
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.user_roles
    WHERE user_id = _user_id
      AND tenant_id = _tenant_id
      AND role::text = ANY(_roles)
  );
$$;

-- Helper: was _target hired by _actor inside _tenant_id?
CREATE OR REPLACE FUNCTION public.was_hired_by(_target uuid, _actor uuid, _tenant_id uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.user_roles
    WHERE user_id = _target AND tenant_id = _tenant_id AND hired_by = _actor
  );
$$;

-- SELECT policy
DROP POLICY IF EXISTS "upo_select" ON public.user_permission_overrides;
CREATE POLICY "upo_select" ON public.user_permission_overrides
FOR SELECT TO authenticated
USING (
  public.is_super_owner(auth.uid())
  OR user_id = auth.uid()
  OR public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['owner'])
  OR (
    public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['manager'])
    AND public.was_hired_by(user_id, auth.uid(), tenant_id)
  )
);

-- INSERT policy
DROP POLICY IF EXISTS "upo_insert" ON public.user_permission_overrides;
CREATE POLICY "upo_insert" ON public.user_permission_overrides
FOR INSERT TO authenticated
WITH CHECK (
  public.is_super_owner(auth.uid())
  OR (
    public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['owner'])
    AND NOT public.user_has_role_in_tenant(user_id, tenant_id, ARRAY['owner'])
    AND (
      public.user_has_role_in_tenant(user_id, tenant_id, ARRAY['manager'])
      OR public.was_hired_by(user_id, auth.uid(), tenant_id)
    )
  )
  OR (
    public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['manager'])
    AND public.was_hired_by(user_id, auth.uid(), tenant_id)
  )
);

-- UPDATE policy
DROP POLICY IF EXISTS "upo_update" ON public.user_permission_overrides;
CREATE POLICY "upo_update" ON public.user_permission_overrides
FOR UPDATE TO authenticated
USING (
  public.is_super_owner(auth.uid())
  OR (
    public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['owner'])
    AND NOT public.user_has_role_in_tenant(user_id, tenant_id, ARRAY['owner'])
    AND (
      public.user_has_role_in_tenant(user_id, tenant_id, ARRAY['manager'])
      OR public.was_hired_by(user_id, auth.uid(), tenant_id)
    )
  )
  OR (
    public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['manager'])
    AND public.was_hired_by(user_id, auth.uid(), tenant_id)
  )
);

-- DELETE policy
DROP POLICY IF EXISTS "upo_delete" ON public.user_permission_overrides;
CREATE POLICY "upo_delete" ON public.user_permission_overrides
FOR DELETE TO authenticated
USING (
  public.is_super_owner(auth.uid())
  OR (
    public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['owner'])
    AND NOT public.user_has_role_in_tenant(user_id, tenant_id, ARRAY['owner'])
    AND (
      public.user_has_role_in_tenant(user_id, tenant_id, ARRAY['manager'])
      OR public.was_hired_by(user_id, auth.uid(), tenant_id)
    )
  )
  OR (
    public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['manager'])
    AND public.was_hired_by(user_id, auth.uid(), tenant_id)
  )
);

-- updated_at trigger
DROP TRIGGER IF EXISTS trg_upo_updated_at ON public.user_permission_overrides;
CREATE TRIGGER trg_upo_updated_at BEFORE UPDATE ON public.user_permission_overrides
FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- 3. Update has_permission() to honor overrides
CREATE OR REPLACE FUNCTION public.has_permission(_user_id uuid, _tenant_id uuid, _permission_key text)
RETURNS boolean
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_override boolean;
BEGIN
  IF public.is_super_owner(_user_id) THEN
    RETURN true;
  END IF;

  SELECT granted INTO v_override
  FROM public.user_permission_overrides
  WHERE user_id = _user_id AND tenant_id = _tenant_id AND permission_key = _permission_key
  LIMIT 1;

  IF v_override IS NOT NULL THEN
    RETURN v_override;
  END IF;

  RETURN EXISTS (
    SELECT 1 FROM public.user_roles ur
    JOIN public.role_permissions rp
      ON rp.builtin_role = ur.role AND rp.role_kind = 'builtin'
     AND (rp.tenant_id = _tenant_id OR rp.tenant_id IS NULL)
    WHERE ur.user_id = _user_id AND ur.tenant_id = _tenant_id
      AND rp.permission_key = _permission_key
  );
END;
$$;


-- =====================================================================

-- SOURCE MIGRATION: 20260708154516_12f5c89f-0f7d-4cb2-a3e5-89ac8612169c.sql
-- =====================================================================


-- =========================================================
-- HR / Payroll system
-- =========================================================

-- Employees ------------------------------------------------
CREATE TABLE public.employees (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id UUID NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  user_id UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  branch_id UUID REFERENCES public.branches(id) ON DELETE SET NULL,
  employee_no TEXT,
  full_name TEXT NOT NULL,
  job_title TEXT,
  department TEXT,
  phone TEXT,
  email TEXT,
  national_id TEXT,
  hire_date DATE NOT NULL DEFAULT CURRENT_DATE,
  contract_type TEXT NOT NULL DEFAULT 'full_time' CHECK (contract_type IN ('full_time','part_time','contract','hourly')),
  base_salary NUMERIC(12,2) NOT NULL DEFAULT 0,
  hourly_rate NUMERIC(10,2) NOT NULL DEFAULT 0,
  bank_name TEXT,
  bank_account TEXT,
  emergency_contact TEXT,
  avatar_url TEXT,
  status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active','suspended','terminated')),
  termination_date DATE,
  notes TEXT,
  created_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE(tenant_id, employee_no)
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.employees TO authenticated;
GRANT ALL ON public.employees TO service_role;
ALTER TABLE public.employees ENABLE ROW LEVEL SECURITY;

CREATE POLICY "employees_read" ON public.employees FOR SELECT TO authenticated
USING (
  public.is_super_owner(auth.uid())
  OR public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['owner'])
  OR (public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['manager','accountant']) AND (branch_id IS NULL OR branch_id IN (SELECT branch_id FROM public.profiles WHERE id = auth.uid())))
  OR user_id = auth.uid()
);
CREATE POLICY "employees_write" ON public.employees FOR ALL TO authenticated
USING (
  public.is_super_owner(auth.uid())
  OR public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['owner'])
  OR (public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['manager']) AND (branch_id IS NULL OR branch_id IN (SELECT branch_id FROM public.profiles WHERE id = auth.uid())))
)
WITH CHECK (
  public.is_super_owner(auth.uid())
  OR public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['owner'])
  OR (public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['manager']) AND (branch_id IS NULL OR branch_id IN (SELECT branch_id FROM public.profiles WHERE id = auth.uid())))
);

CREATE TRIGGER employees_updated_at BEFORE UPDATE ON public.employees FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();
CREATE INDEX idx_employees_tenant ON public.employees(tenant_id);
CREATE INDEX idx_employees_branch ON public.employees(branch_id);
CREATE INDEX idx_employees_user ON public.employees(user_id);

-- Leave types ---------------------------------------------
CREATE TABLE public.leave_types (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id UUID NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  days_per_year INTEGER NOT NULL DEFAULT 0,
  is_paid BOOLEAN NOT NULL DEFAULT true,
  requires_approval BOOLEAN NOT NULL DEFAULT true,
  color TEXT DEFAULT '#3b82f6',
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.leave_types TO authenticated;
GRANT ALL ON public.leave_types TO service_role;
ALTER TABLE public.leave_types ENABLE ROW LEVEL SECURITY;

CREATE POLICY "leave_types_read" ON public.leave_types FOR SELECT TO authenticated
USING (
  public.is_super_owner(auth.uid())
  OR EXISTS (SELECT 1 FROM public.user_roles WHERE user_id = auth.uid() AND tenant_id = leave_types.tenant_id)
);
CREATE POLICY "leave_types_write" ON public.leave_types FOR ALL TO authenticated
USING (
  public.is_super_owner(auth.uid())
  OR public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['owner','manager'])
) WITH CHECK (
  public.is_super_owner(auth.uid())
  OR public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['owner','manager'])
);
CREATE TRIGGER leave_types_updated_at BEFORE UPDATE ON public.leave_types FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- Leave requests ------------------------------------------
CREATE TABLE public.leave_requests (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id UUID NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  employee_id UUID NOT NULL REFERENCES public.employees(id) ON DELETE CASCADE,
  leave_type_id UUID REFERENCES public.leave_types(id) ON DELETE SET NULL,
  start_date DATE NOT NULL,
  end_date DATE NOT NULL,
  days_count NUMERIC(5,2) NOT NULL DEFAULT 1,
  reason TEXT,
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','approved','rejected','cancelled')),
  approved_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  approved_at TIMESTAMPTZ,
  rejection_reason TEXT,
  created_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.leave_requests TO authenticated;
GRANT ALL ON public.leave_requests TO service_role;
ALTER TABLE public.leave_requests ENABLE ROW LEVEL SECURITY;

CREATE POLICY "leave_requests_read" ON public.leave_requests FOR SELECT TO authenticated
USING (
  public.is_super_owner(auth.uid())
  OR public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['owner','manager','accountant'])
  OR EXISTS (SELECT 1 FROM public.employees e WHERE e.id = leave_requests.employee_id AND e.user_id = auth.uid())
);
CREATE POLICY "leave_requests_write" ON public.leave_requests FOR ALL TO authenticated
USING (
  public.is_super_owner(auth.uid())
  OR public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['owner','manager'])
  OR EXISTS (SELECT 1 FROM public.employees e WHERE e.id = leave_requests.employee_id AND e.user_id = auth.uid() AND leave_requests.status = 'pending')
) WITH CHECK (
  public.is_super_owner(auth.uid())
  OR public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['owner','manager'])
  OR EXISTS (SELECT 1 FROM public.employees e WHERE e.id = leave_requests.employee_id AND e.user_id = auth.uid())
);
CREATE TRIGGER leave_requests_updated_at BEFORE UPDATE ON public.leave_requests FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();
CREATE INDEX idx_leave_requests_employee ON public.leave_requests(employee_id);
CREATE INDEX idx_leave_requests_tenant_status ON public.leave_requests(tenant_id, status);

-- Attendance ----------------------------------------------
CREATE TABLE public.attendance (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id UUID NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  employee_id UUID NOT NULL REFERENCES public.employees(id) ON DELETE CASCADE,
  date DATE NOT NULL,
  check_in TIMESTAMPTZ,
  check_out TIMESTAMPTZ,
  hours_worked NUMERIC(6,2) NOT NULL DEFAULT 0,
  is_late BOOLEAN NOT NULL DEFAULT false,
  status TEXT NOT NULL DEFAULT 'present' CHECK (status IN ('present','absent','leave','holiday','half_day')),
  notes TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE(employee_id, date)
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.attendance TO authenticated;
GRANT ALL ON public.attendance TO service_role;
ALTER TABLE public.attendance ENABLE ROW LEVEL SECURITY;

CREATE POLICY "attendance_read" ON public.attendance FOR SELECT TO authenticated
USING (
  public.is_super_owner(auth.uid())
  OR public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['owner','manager','accountant'])
  OR EXISTS (SELECT 1 FROM public.employees e WHERE e.id = attendance.employee_id AND e.user_id = auth.uid())
);
CREATE POLICY "attendance_write" ON public.attendance FOR ALL TO authenticated
USING (
  public.is_super_owner(auth.uid())
  OR public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['owner','manager'])
) WITH CHECK (
  public.is_super_owner(auth.uid())
  OR public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['owner','manager'])
);
CREATE TRIGGER attendance_updated_at BEFORE UPDATE ON public.attendance FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();
CREATE INDEX idx_attendance_employee_date ON public.attendance(employee_id, date DESC);

-- Bonuses -------------------------------------------------
CREATE TABLE public.bonuses (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id UUID NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  employee_id UUID NOT NULL REFERENCES public.employees(id) ON DELETE CASCADE,
  amount NUMERIC(12,2) NOT NULL,
  reason TEXT,
  bonus_type TEXT NOT NULL DEFAULT 'other' CHECK (bonus_type IN ('performance','eid','annual','overtime','other')),
  applied_date DATE NOT NULL DEFAULT CURRENT_DATE,
  payroll_item_id UUID,
  created_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.bonuses TO authenticated;
GRANT ALL ON public.bonuses TO service_role;
ALTER TABLE public.bonuses ENABLE ROW LEVEL SECURITY;

CREATE POLICY "bonuses_read" ON public.bonuses FOR SELECT TO authenticated
USING (
  public.is_super_owner(auth.uid())
  OR public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['owner','manager','accountant'])
  OR EXISTS (SELECT 1 FROM public.employees e WHERE e.id = bonuses.employee_id AND e.user_id = auth.uid())
);
CREATE POLICY "bonuses_write" ON public.bonuses FOR ALL TO authenticated
USING (
  public.is_super_owner(auth.uid())
  OR public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['owner','manager'])
) WITH CHECK (
  public.is_super_owner(auth.uid())
  OR public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['owner','manager'])
);
CREATE TRIGGER bonuses_updated_at BEFORE UPDATE ON public.bonuses FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();
CREATE INDEX idx_bonuses_employee ON public.bonuses(employee_id);

-- Deductions ----------------------------------------------
CREATE TABLE public.deductions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id UUID NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  employee_id UUID NOT NULL REFERENCES public.employees(id) ON DELETE CASCADE,
  amount NUMERIC(12,2) NOT NULL,
  reason TEXT,
  deduction_type TEXT NOT NULL DEFAULT 'other' CHECK (deduction_type IN ('absence','late','advance','insurance','loan','other')),
  applied_date DATE NOT NULL DEFAULT CURRENT_DATE,
  payroll_item_id UUID,
  created_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.deductions TO authenticated;
GRANT ALL ON public.deductions TO service_role;
ALTER TABLE public.deductions ENABLE ROW LEVEL SECURITY;

CREATE POLICY "deductions_read" ON public.deductions FOR SELECT TO authenticated
USING (
  public.is_super_owner(auth.uid())
  OR public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['owner','manager','accountant'])
  OR EXISTS (SELECT 1 FROM public.employees e WHERE e.id = deductions.employee_id AND e.user_id = auth.uid())
);
CREATE POLICY "deductions_write" ON public.deductions FOR ALL TO authenticated
USING (
  public.is_super_owner(auth.uid())
  OR public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['owner','manager'])
) WITH CHECK (
  public.is_super_owner(auth.uid())
  OR public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['owner','manager'])
);
CREATE TRIGGER deductions_updated_at BEFORE UPDATE ON public.deductions FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();
CREATE INDEX idx_deductions_employee ON public.deductions(employee_id);

-- Payroll runs --------------------------------------------
CREATE TABLE public.payroll_runs (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id UUID NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  branch_id UUID REFERENCES public.branches(id) ON DELETE SET NULL,
  period_month INTEGER NOT NULL CHECK (period_month BETWEEN 1 AND 12),
  period_year INTEGER NOT NULL CHECK (period_year BETWEEN 2020 AND 2100),
  total_gross NUMERIC(14,2) NOT NULL DEFAULT 0,
  total_bonuses NUMERIC(14,2) NOT NULL DEFAULT 0,
  total_deductions NUMERIC(14,2) NOT NULL DEFAULT 0,
  total_net NUMERIC(14,2) NOT NULL DEFAULT 0,
  status TEXT NOT NULL DEFAULT 'draft' CHECK (status IN ('draft','approved','paid','cancelled')),
  approved_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  approved_at TIMESTAMPTZ,
  paid_at TIMESTAMPTZ,
  notes TEXT,
  created_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE(tenant_id, branch_id, period_year, period_month)
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.payroll_runs TO authenticated;
GRANT ALL ON public.payroll_runs TO service_role;
ALTER TABLE public.payroll_runs ENABLE ROW LEVEL SECURITY;

CREATE POLICY "payroll_runs_read" ON public.payroll_runs FOR SELECT TO authenticated
USING (
  public.is_super_owner(auth.uid())
  OR public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['owner','accountant'])
  OR (public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['manager']) AND (branch_id IS NULL OR branch_id IN (SELECT branch_id FROM public.profiles WHERE id = auth.uid())))
);
CREATE POLICY "payroll_runs_write" ON public.payroll_runs FOR ALL TO authenticated
USING (
  public.is_super_owner(auth.uid())
  OR public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['owner'])
  OR (public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['manager']) AND (branch_id IS NULL OR branch_id IN (SELECT branch_id FROM public.profiles WHERE id = auth.uid())))
) WITH CHECK (
  public.is_super_owner(auth.uid())
  OR public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['owner'])
  OR (public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['manager']) AND (branch_id IS NULL OR branch_id IN (SELECT branch_id FROM public.profiles WHERE id = auth.uid())))
);
CREATE TRIGGER payroll_runs_updated_at BEFORE UPDATE ON public.payroll_runs FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- Payroll items -------------------------------------------
CREATE TABLE public.payroll_items (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id UUID NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  payroll_run_id UUID NOT NULL REFERENCES public.payroll_runs(id) ON DELETE CASCADE,
  employee_id UUID NOT NULL REFERENCES public.employees(id) ON DELETE CASCADE,
  base_salary NUMERIC(12,2) NOT NULL DEFAULT 0,
  bonuses_total NUMERIC(12,2) NOT NULL DEFAULT 0,
  deductions_total NUMERIC(12,2) NOT NULL DEFAULT 0,
  overtime_amount NUMERIC(12,2) NOT NULL DEFAULT 0,
  gross NUMERIC(12,2) NOT NULL DEFAULT 0,
  net NUMERIC(12,2) NOT NULL DEFAULT 0,
  notes TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE(payroll_run_id, employee_id)
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.payroll_items TO authenticated;
GRANT ALL ON public.payroll_items TO service_role;
ALTER TABLE public.payroll_items ENABLE ROW LEVEL SECURITY;

CREATE POLICY "payroll_items_read" ON public.payroll_items FOR SELECT TO authenticated
USING (
  public.is_super_owner(auth.uid())
  OR public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['owner','manager','accountant'])
  OR EXISTS (SELECT 1 FROM public.employees e WHERE e.id = payroll_items.employee_id AND e.user_id = auth.uid())
);
CREATE POLICY "payroll_items_write" ON public.payroll_items FOR ALL TO authenticated
USING (
  public.is_super_owner(auth.uid())
  OR public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['owner','manager'])
) WITH CHECK (
  public.is_super_owner(auth.uid())
  OR public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['owner','manager'])
);
CREATE TRIGGER payroll_items_updated_at BEFORE UPDATE ON public.payroll_items FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();
CREATE INDEX idx_payroll_items_run ON public.payroll_items(payroll_run_id);

-- Add FK from bonuses/deductions.payroll_item_id ----------
ALTER TABLE public.bonuses ADD CONSTRAINT bonuses_payroll_item_fk FOREIGN KEY (payroll_item_id) REFERENCES public.payroll_items(id) ON DELETE SET NULL;
ALTER TABLE public.deductions ADD CONSTRAINT deductions_payroll_item_fk FOREIGN KEY (payroll_item_id) REFERENCES public.payroll_items(id) ON DELETE SET NULL;

-- Audit triggers on new HR tables -------------------------
CREATE TRIGGER audit_employees AFTER INSERT OR UPDATE OR DELETE ON public.employees FOR EACH ROW EXECUTE FUNCTION public.log_audit_change();
CREATE TRIGGER audit_payroll_runs AFTER INSERT OR UPDATE OR DELETE ON public.payroll_runs FOR EACH ROW EXECUTE FUNCTION public.log_audit_change();
CREATE TRIGGER audit_leave_requests AFTER INSERT OR UPDATE OR DELETE ON public.leave_requests FOR EACH ROW EXECUTE FUNCTION public.log_audit_change();
CREATE TRIGGER audit_bonuses AFTER INSERT OR UPDATE OR DELETE ON public.bonuses FOR EACH ROW EXECUTE FUNCTION public.log_audit_change();
CREATE TRIGGER audit_deductions AFTER INSERT OR UPDATE OR DELETE ON public.deductions FOR EACH ROW EXECUTE FUNCTION public.log_audit_change();

-- Permissions catalog additions ---------------------------
INSERT INTO public.permissions(key, label_ar, label_en, category) VALUES
  ('hr.view', 'عرض الموارد البشرية', 'View HR', 'hr'),
  ('hr.manage', 'إدارة الموارد البشرية', 'Manage HR', 'hr'),
  ('leaves.approve', 'اعتماد الإجازات', 'Approve leaves', 'hr'),
  ('payroll.run', 'تشغيل الرواتب', 'Run payroll', 'payroll'),
  ('payroll.approve', 'اعتماد الرواتب', 'Approve payroll', 'payroll')
ON CONFLICT (key) DO NOTHING;

-- Wire defaults to builtin roles --------------------------
INSERT INTO public.role_permissions(role_kind, builtin_role, permission_key, tenant_id) VALUES
  ('builtin', 'owner', 'hr.view', NULL),
  ('builtin', 'owner', 'hr.manage', NULL),
  ('builtin', 'owner', 'leaves.approve', NULL),
  ('builtin', 'owner', 'payroll.run', NULL),
  ('builtin', 'owner', 'payroll.approve', NULL),
  ('builtin', 'manager', 'hr.view', NULL),
  ('builtin', 'manager', 'hr.manage', NULL),
  ('builtin', 'manager', 'leaves.approve', NULL),
  ('builtin', 'manager', 'payroll.run', NULL),
  ('builtin', 'accountant', 'hr.view', NULL),
  ('builtin', 'accountant', 'payroll.run', NULL)
ON CONFLICT DO NOTHING;


-- =====================================================================

-- SOURCE MIGRATION: 20260713042737_a94617b9-318b-412a-85c3-7a9fad166275.sql
-- =====================================================================


-- Attendance: prepare for richer statuses + biometric integration
ALTER TABLE public.attendance
  ADD COLUMN IF NOT EXISTS source TEXT DEFAULT 'manual',
  ADD COLUMN IF NOT EXISTS device_id TEXT,
  ADD COLUMN IF NOT EXISTS biometric_ref TEXT,
  ADD COLUMN IF NOT EXISTS late_minutes NUMERIC(6,2) DEFAULT 0,
  ADD COLUMN IF NOT EXISTS early_leave_minutes NUMERIC(6,2) DEFAULT 0,
  ADD COLUMN IF NOT EXISTS overtime_hours NUMERIC(6,2) DEFAULT 0;

-- Employees: salary type + auto-derived rates + schedule
ALTER TABLE public.employees
  ADD COLUMN IF NOT EXISTS salary_type TEXT DEFAULT 'monthly',
  ADD COLUMN IF NOT EXISTS daily_salary NUMERIC(12,2),
  ADD COLUMN IF NOT EXISTS hourly_salary NUMERIC(12,2),
  ADD COLUMN IF NOT EXISTS working_hours_per_day NUMERIC(4,2) DEFAULT 8,
  ADD COLUMN IF NOT EXISTS working_days_per_month INTEGER DEFAULT 26,
  ADD COLUMN IF NOT EXISTS work_schedule JSONB;

-- Payroll items: enterprise breakdown
ALTER TABLE public.payroll_items
  ADD COLUMN IF NOT EXISTS working_hours NUMERIC(8,2) DEFAULT 0,
  ADD COLUMN IF NOT EXISTS attendance_days NUMERIC(6,2) DEFAULT 0,
  ADD COLUMN IF NOT EXISTS overtime_hours NUMERIC(8,2) DEFAULT 0,
  ADD COLUMN IF NOT EXISTS overtime_amount NUMERIC(12,2) DEFAULT 0,
  ADD COLUMN IF NOT EXISTS incentives_total NUMERIC(12,2) DEFAULT 0,
  ADD COLUMN IF NOT EXISTS absence_deduction NUMERIC(12,2) DEFAULT 0,
  ADD COLUMN IF NOT EXISTS late_deduction NUMERIC(12,2) DEFAULT 0,
  ADD COLUMN IF NOT EXISTS holidays_count INTEGER DEFAULT 0,
  ADD COLUMN IF NOT EXISTS leave_days INTEGER DEFAULT 0,
  ADD COLUMN IF NOT EXISTS daily_rate NUMERIC(12,2),
  ADD COLUMN IF NOT EXISTS hourly_rate NUMERIC(12,2);

-- Payroll runs: reject reason
ALTER TABLE public.payroll_runs
  ADD COLUMN IF NOT EXISTS rejection_reason TEXT,
  ADD COLUMN IF NOT EXISTS rejected_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS rejected_by UUID;


-- =====================================================================

-- SOURCE MIGRATION: 20260713052537_47658ce2-66b0-4b5a-8503-949464409d3c.sql
-- =====================================================================


-- Release 1.2 — Enterprise User Management (additive, backward compatible)

-- 1) account_status enum
DO $$ BEGIN
  CREATE TYPE public.account_status AS ENUM ('active','suspended','frozen','pending_approval','password_expired','archived');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

-- 2) Extend profiles (all nullable / safe defaults)
ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS employee_no TEXT,
  ADD COLUMN IF NOT EXISTS national_id TEXT,
  ADD COLUMN IF NOT EXISTS job_title TEXT,
  ADD COLUMN IF NOT EXISTS email TEXT,
  ADD COLUMN IF NOT EXISTS department_id UUID,
  ADD COLUMN IF NOT EXISTS company_id UUID,
  ADD COLUMN IF NOT EXISTS employment_date DATE,
  ADD COLUMN IF NOT EXISTS status public.account_status NOT NULL DEFAULT 'active',
  ADD COLUMN IF NOT EXISTS must_change_password BOOLEAN NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS last_ip TEXT,
  ADD COLUMN IF NOT EXISTS last_device TEXT,
  ADD COLUMN IF NOT EXISTS last_user_agent TEXT,
  ADD COLUMN IF NOT EXISTS password_changed_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS approved_by UUID,
  ADD COLUMN IF NOT EXISTS approved_at TIMESTAMPTZ;

-- 3) Extend branches
ALTER TABLE public.branches
  ADD COLUMN IF NOT EXISTS photo_url TEXT,
  ADD COLUMN IF NOT EXISTS status TEXT NOT NULL DEFAULT 'active';

-- 4) Extend user_roles
ALTER TABLE public.user_roles
  ADD COLUMN IF NOT EXISTS department_id UUID,
  ADD COLUMN IF NOT EXISTS company_id UUID;

-- 5) Tenants — password policy
ALTER TABLE public.tenants
  ADD COLUMN IF NOT EXISTS password_max_age_days INTEGER,
  ADD COLUMN IF NOT EXISTS require_owner_approval BOOLEAN NOT NULL DEFAULT true;

-- 6) Companies (architecture only)
CREATE TABLE IF NOT EXISTS public.companies (
  id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  tenant_id UUID NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  legal_name TEXT,
  tax_number TEXT,
  logo_url TEXT,
  description TEXT,
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.companies TO authenticated;
GRANT ALL ON public.companies TO service_role;
ALTER TABLE public.companies ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "companies_tenant_read" ON public.companies;
CREATE POLICY "companies_tenant_read" ON public.companies FOR SELECT TO authenticated
  USING (public.is_super_owner(auth.uid()) OR EXISTS (SELECT 1 FROM public.user_roles ur WHERE ur.user_id = auth.uid() AND ur.tenant_id = companies.tenant_id));
DROP POLICY IF EXISTS "companies_admin_write" ON public.companies;
CREATE POLICY "companies_admin_write" ON public.companies FOR ALL TO authenticated
  USING (public.is_super_owner(auth.uid()) OR public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['owner','manager']))
  WITH CHECK (public.is_super_owner(auth.uid()) OR public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['owner','manager']));

-- 7) Departments
CREATE TABLE IF NOT EXISTS public.departments (
  id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  tenant_id UUID NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  branch_id UUID REFERENCES public.branches(id) ON DELETE SET NULL,
  company_id UUID REFERENCES public.companies(id) ON DELETE SET NULL,
  name TEXT NOT NULL,
  description TEXT,
  photo_url TEXT,
  manager_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.departments TO authenticated;
GRANT ALL ON public.departments TO service_role;
ALTER TABLE public.departments ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "departments_tenant_read" ON public.departments;
CREATE POLICY "departments_tenant_read" ON public.departments FOR SELECT TO authenticated
  USING (public.is_super_owner(auth.uid()) OR EXISTS (SELECT 1 FROM public.user_roles ur WHERE ur.user_id = auth.uid() AND ur.tenant_id = departments.tenant_id));
DROP POLICY IF EXISTS "departments_admin_write" ON public.departments;
CREATE POLICY "departments_admin_write" ON public.departments FOR ALL TO authenticated
  USING (public.is_super_owner(auth.uid()) OR public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['owner','manager']))
  WITH CHECK (public.is_super_owner(auth.uid()) OR public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['owner','manager']));

-- 8) Job titles
CREATE TABLE IF NOT EXISTS public.job_titles (
  id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  tenant_id UUID NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  description TEXT,
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (tenant_id, name)
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.job_titles TO authenticated;
GRANT ALL ON public.job_titles TO service_role;
ALTER TABLE public.job_titles ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "job_titles_tenant_read" ON public.job_titles;
CREATE POLICY "job_titles_tenant_read" ON public.job_titles FOR SELECT TO authenticated
  USING (public.is_super_owner(auth.uid()) OR EXISTS (SELECT 1 FROM public.user_roles ur WHERE ur.user_id = auth.uid() AND ur.tenant_id = job_titles.tenant_id));
DROP POLICY IF EXISTS "job_titles_admin_write" ON public.job_titles;
CREATE POLICY "job_titles_admin_write" ON public.job_titles FOR ALL TO authenticated
  USING (public.is_super_owner(auth.uid()) OR public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['owner','manager']))
  WITH CHECK (public.is_super_owner(auth.uid()) OR public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['owner','manager']));

-- 9) Employment types
CREATE TABLE IF NOT EXISTS public.employment_types (
  id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  tenant_id UUID NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  description TEXT,
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (tenant_id, name)
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.employment_types TO authenticated;
GRANT ALL ON public.employment_types TO service_role;
ALTER TABLE public.employment_types ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "employment_types_tenant_read" ON public.employment_types;
CREATE POLICY "employment_types_tenant_read" ON public.employment_types FOR SELECT TO authenticated
  USING (public.is_super_owner(auth.uid()) OR EXISTS (SELECT 1 FROM public.user_roles ur WHERE ur.user_id = auth.uid() AND ur.tenant_id = employment_types.tenant_id));
DROP POLICY IF EXISTS "employment_types_admin_write" ON public.employment_types;
CREATE POLICY "employment_types_admin_write" ON public.employment_types FOR ALL TO authenticated
  USING (public.is_super_owner(auth.uid()) OR public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['owner','manager']))
  WITH CHECK (public.is_super_owner(auth.uid()) OR public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['owner','manager']));

-- 10) Login history
CREATE TABLE IF NOT EXISTS public.login_history (
  id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  tenant_id UUID REFERENCES public.tenants(id) ON DELETE SET NULL,
  event TEXT NOT NULL DEFAULT 'login',
  login_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  logout_at TIMESTAMPTZ,
  ip TEXT,
  user_agent TEXT,
  browser TEXT,
  os TEXT,
  device TEXT,
  session_duration_seconds INTEGER
);
GRANT SELECT, INSERT, UPDATE ON public.login_history TO authenticated;
GRANT ALL ON public.login_history TO service_role;
ALTER TABLE public.login_history ENABLE ROW LEVEL SECURITY;
CREATE INDEX IF NOT EXISTS idx_login_history_user ON public.login_history(user_id, login_at DESC);
CREATE INDEX IF NOT EXISTS idx_login_history_tenant ON public.login_history(tenant_id, login_at DESC);
DROP POLICY IF EXISTS "login_history_self_read" ON public.login_history;
CREATE POLICY "login_history_self_read" ON public.login_history FOR SELECT TO authenticated
  USING (auth.uid() = user_id
    OR public.is_super_owner(auth.uid())
    OR (tenant_id IS NOT NULL AND public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['owner','manager'])));
DROP POLICY IF EXISTS "login_history_self_write" ON public.login_history;
CREATE POLICY "login_history_self_write" ON public.login_history FOR INSERT TO authenticated
  WITH CHECK (auth.uid() = user_id);
DROP POLICY IF EXISTS "login_history_self_update" ON public.login_history;
CREATE POLICY "login_history_self_update" ON public.login_history FOR UPDATE TO authenticated
  USING (auth.uid() = user_id) WITH CHECK (auth.uid() = user_id);

-- 11) Notifications architecture
CREATE TABLE IF NOT EXISTS public.notifications (
  id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  tenant_id UUID REFERENCES public.tenants(id) ON DELETE CASCADE,
  audience_type TEXT NOT NULL CHECK (audience_type IN ('owner','manager','branch','department','user','all')),
  audience_id UUID,
  kind TEXT NOT NULL,
  urgency TEXT NOT NULL DEFAULT 'normal' CHECK (urgency IN ('low','normal','urgent','critical')),
  title TEXT NOT NULL,
  body TEXT,
  payload JSONB NOT NULL DEFAULT '{}'::jsonb,
  scheduled_for TIMESTAMPTZ,
  delivered_at TIMESTAMPTZ,
  read_at TIMESTAMPTZ,
  created_by UUID,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT, UPDATE ON public.notifications TO authenticated;
GRANT ALL ON public.notifications TO service_role;
ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;
CREATE INDEX IF NOT EXISTS idx_notifications_tenant ON public.notifications(tenant_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_notifications_audience ON public.notifications(audience_type, audience_id);
DROP POLICY IF EXISTS "notifications_read" ON public.notifications;
CREATE POLICY "notifications_read" ON public.notifications FOR SELECT TO authenticated
  USING (public.is_super_owner(auth.uid())
    OR (tenant_id IS NOT NULL AND EXISTS (SELECT 1 FROM public.user_roles ur WHERE ur.user_id = auth.uid() AND ur.tenant_id = notifications.tenant_id)));
DROP POLICY IF EXISTS "notifications_admin_write" ON public.notifications;
CREATE POLICY "notifications_admin_write" ON public.notifications FOR ALL TO authenticated
  USING (public.is_super_owner(auth.uid()) OR (tenant_id IS NOT NULL AND public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['owner','manager'])))
  WITH CHECK (public.is_super_owner(auth.uid()) OR (tenant_id IS NOT NULL AND public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY['owner','manager'])));

-- 12) Custom roles — copied_from
ALTER TABLE public.custom_roles
  ADD COLUMN IF NOT EXISTS copied_from_builtin public.app_role,
  ADD COLUMN IF NOT EXISTS copied_from_custom UUID REFERENCES public.custom_roles(id) ON DELETE SET NULL;

-- 13) Immutable audit_logs — revoke delete
REVOKE DELETE ON public.audit_logs FROM PUBLIC;
REVOKE DELETE ON public.audit_logs FROM authenticated;
REVOKE DELETE ON public.audit_logs FROM anon;
DROP POLICY IF EXISTS "audit_logs_no_delete" ON public.audit_logs;
CREATE POLICY "audit_logs_no_delete" ON public.audit_logs FOR DELETE TO authenticated USING (false);

-- 14) Permission catalog seed (idempotent — ~150 keys)
INSERT INTO public.permissions (key, label_ar, label_en, category, description) VALUES
  -- dashboard
  ('dashboard.view','عرض لوحة التحكم','View Dashboard','dashboard',NULL),
  -- pos / sales
  ('pos.view','عرض نقطة البيع','View POS','sales',NULL),
  ('pos.create_sale','إنشاء بيع','Create sale','sales',NULL),
  ('pos.refund','استرجاع','Refund','sales',NULL),
  ('pos.hold','تعليق فاتورة','Hold ticket','sales',NULL),
  ('sales.view','عرض المبيعات','View sales','sales',NULL),
  ('sales.export','تصدير المبيعات','Export sales','sales',NULL),
  ('sales.print','طباعة الفاتورة','Print invoice','sales',NULL),
  ('sales.delete','حذف بيع','Delete sale','sales',NULL),
  ('sales.approve','اعتماد بيع','Approve sale','sales',NULL),
  ('sales.reject','رفض بيع','Reject sale','sales',NULL),
  -- cash sessions
  ('cash.view','عرض جلسات الصندوق','View cash sessions','sales',NULL),
  ('cash.open','فتح صندوق','Open cash session','sales',NULL),
  ('cash.close','إغلاق صندوق','Close cash session','sales',NULL),
  -- products / catalog
  ('products.view','عرض المنتجات','View products','catalog',NULL),
  ('products.create','إضافة منتج','Create product','catalog',NULL),
  ('products.edit','تعديل منتج','Edit product','catalog',NULL),
  ('products.delete','حذف منتج','Delete product','catalog',NULL),
  ('products.import','استيراد منتجات','Import products','catalog',NULL),
  ('products.export','تصدير منتجات','Export products','catalog',NULL),
  ('categories.view','عرض الأقسام','View categories','catalog',NULL),
  ('categories.manage','إدارة الأقسام','Manage categories','catalog',NULL),
  -- inventory
  ('inventory.view','عرض المخزون','View inventory','inventory',NULL),
  ('inventory.adjust','تعديل المخزون','Adjust inventory','inventory',NULL),
  ('inventory.transfer','نقل المخزون','Transfer inventory','inventory',NULL),
  ('inventory.movements.view','عرض حركات المخزون','View inventory movements','inventory',NULL),
  ('inventory.export','تصدير المخزون','Export inventory','inventory',NULL),
  -- purchases
  ('purchases.view','عرض المشتريات','View purchases','inventory',NULL),
  ('purchases.create','إنشاء أمر شراء','Create purchase','inventory',NULL),
  ('purchases.edit','تعديل مشتريات','Edit purchase','inventory',NULL),
  ('purchases.approve','اعتماد مشتريات','Approve purchase','inventory',NULL),
  ('purchases.delete','حذف مشتريات','Delete purchase','inventory',NULL),
  ('suppliers.view','عرض الموردين','View suppliers','inventory',NULL),
  ('suppliers.manage','إدارة الموردين','Manage suppliers','inventory',NULL),
  -- crm
  ('customers.view','عرض العملاء','View customers','crm',NULL),
  ('customers.manage','إدارة العملاء','Manage customers','crm',NULL),
  ('customers.export','تصدير العملاء','Export customers','crm',NULL),
  -- finance
  ('expenses.view','عرض المصاريف','View expenses','finance',NULL),
  ('expenses.manage','إدارة المصاريف','Manage expenses','finance',NULL),
  ('expenses.approve','اعتماد مصروف','Approve expense','finance',NULL),
  ('expense_categories.manage','إدارة أقسام المصاريف','Manage expense categories','finance',NULL),
  -- reports
  ('reports.view','عرض التقارير','View reports','reports',NULL),
  ('reports.export','تصدير التقارير','Export reports','reports',NULL),
  ('reports.filter','تصفية التقارير','Filter reports','reports',NULL),
  -- branches
  ('branches.view','عرض الفروع','View branches','branches',NULL),
  ('branches.create','إضافة فرع','Create branch','branches',NULL),
  ('branches.edit','تعديل فرع','Edit branch','branches',NULL),
  ('branches.delete','حذف فرع','Delete branch','branches',NULL),
  ('branches.manage','إدارة الفروع','Manage branches','branches',NULL),
  -- users
  ('users.view','عرض المستخدمين','View users','users',NULL),
  ('users.create','إضافة مستخدم','Create user','users',NULL),
  ('users.edit','تعديل مستخدم','Edit user','users',NULL),
  ('users.delete','حذف مستخدم','Delete user','users',NULL),
  ('users.suspend','تعليق مستخدم','Suspend user','users',NULL),
  ('users.freeze','تجميد مستخدم','Freeze user','users',NULL),
  ('users.archive','أرشفة مستخدم','Archive user','users',NULL),
  ('users.approve','اعتماد مستخدم','Approve user','users',NULL),
  ('users.reset_password','إعادة تعيين كلمة السر','Reset password','users',NULL),
  ('users.change_role','تغيير الدور','Change role','users',NULL),
  ('users.change_branch','تغيير الفرع','Change branch','users',NULL),
  ('users.change_department','تغيير القسم','Change department','users',NULL),
  ('users.change_company','تغيير الشركة','Change company','users',NULL),
  ('users.force_password_reset','إجبار تغيير كلمة السر','Force password reset','users',NULL),
  ('users.export','تصدير المستخدمين','Export users','users',NULL),
  -- roles / permissions
  ('roles.view','عرض الأدوار','View roles','system',NULL),
  ('roles.manage','إدارة الأدوار','Manage roles','system',NULL),
  ('permissions.view','عرض الصلاحيات','View permissions','system',NULL),
  ('permissions.manage','إدارة الصلاحيات','Manage permissions','system',NULL),
  -- companies / departments / job titles / employment types
  ('companies.view','عرض الشركات','View companies','system',NULL),
  ('companies.manage','إدارة الشركات','Manage companies','system',NULL),
  ('departments.view','عرض الأقسام الإدارية','View departments','system',NULL),
  ('departments.manage','إدارة الأقسام الإدارية','Manage departments','system',NULL),
  ('job_titles.view','عرض المسميات الوظيفية','View job titles','system',NULL),
  ('job_titles.manage','إدارة المسميات الوظيفية','Manage job titles','system',NULL),
  ('employment_types.view','عرض أنواع التوظيف','View employment types','system',NULL),
  ('employment_types.manage','إدارة أنواع التوظيف','Manage employment types','system',NULL),
  -- system / audit
  ('audit.view','عرض سجل التدقيق','View audit logs','system',NULL),
  ('audit.export','تصدير سجل التدقيق','Export audit logs','system',NULL),
  ('login_history.view','عرض سجل الدخول','View login history','system',NULL),
  ('settings.view','عرض الإعدادات','View settings','system',NULL),
  ('settings.manage','إدارة الإعدادات','Manage settings','system',NULL),
  ('owner_center.access','الوصول لمركز تحكم المالك','Access Owner Center','system',NULL),
  -- HR
  ('hr.employees.view','عرض الموظفين','View employees','operations',NULL),
  ('hr.employees.manage','إدارة الموظفين','Manage employees','operations',NULL),
  ('hr.attendance.view','عرض الحضور','View attendance','operations',NULL),
  ('hr.attendance.manage','إدارة الحضور','Manage attendance','operations',NULL),
  ('hr.leaves.view','عرض الإجازات','View leaves','operations',NULL),
  ('hr.leaves.approve','اعتماد إجازات','Approve leaves','operations',NULL),
  ('hr.leaves.reject','رفض إجازات','Reject leaves','operations',NULL),
  ('hr.payroll.view','عرض الرواتب','View payroll','operations',NULL),
  ('hr.payroll.manage','إدارة الرواتب','Manage payroll','operations',NULL),
  ('hr.compensation.view','عرض التعويضات','View compensation','operations',NULL),
  ('hr.compensation.manage','إدارة التعويضات','Manage compensation','operations',NULL),
  -- notifications
  ('notifications.view','عرض الإشعارات','View notifications','system',NULL),
  ('notifications.manage','إدارة الإشعارات','Manage notifications','system',NULL)
ON CONFLICT (key) DO NOTHING;

-- 15) Default builtin role permissions — owner gets all, others get sensible subset
-- Owner: all
INSERT INTO public.role_permissions (tenant_id, role_kind, builtin_role, permission_key)
SELECT NULL, 'builtin', 'owner'::public.app_role, key FROM public.permissions
ON CONFLICT DO NOTHING;

-- Manager: everything except owner_center + user destructive
INSERT INTO public.role_permissions (tenant_id, role_kind, builtin_role, permission_key)
SELECT NULL, 'builtin', 'manager'::public.app_role, key FROM public.permissions
WHERE key NOT IN ('owner_center.access','users.delete','users.archive','users.change_company','companies.manage','roles.manage','permissions.manage')
ON CONFLICT DO NOTHING;

-- Cashier: POS, view products, view customers
INSERT INTO public.role_permissions (tenant_id, role_kind, builtin_role, permission_key)
SELECT NULL, 'builtin', 'cashier'::public.app_role, k FROM (VALUES
  ('dashboard.view'),('pos.view'),('pos.create_sale'),('pos.hold'),('sales.print'),
  ('sales.view'),('products.view'),('customers.view'),('cash.view'),('cash.open'),('cash.close')
) AS t(k)
ON CONFLICT DO NOTHING;

-- Accountant
INSERT INTO public.role_permissions (tenant_id, role_kind, builtin_role, permission_key)
SELECT NULL, 'builtin', 'accountant'::public.app_role, k FROM (VALUES
  ('dashboard.view'),('sales.view'),('sales.export'),('reports.view'),('reports.export'),('reports.filter'),
  ('expenses.view'),('expenses.manage'),('expenses.approve'),('expense_categories.manage'),
  ('purchases.view'),('customers.view'),('audit.view'),('hr.payroll.view')
) AS t(k)
ON CONFLICT DO NOTHING;

-- Warehouse
INSERT INTO public.role_permissions (tenant_id, role_kind, builtin_role, permission_key)
SELECT NULL, 'builtin', 'warehouse'::public.app_role, k FROM (VALUES
  ('dashboard.view'),('inventory.view'),('inventory.adjust'),('inventory.transfer'),('inventory.movements.view'),('inventory.export'),
  ('products.view'),('purchases.view'),('purchases.create'),('purchases.edit'),('suppliers.view'),('suppliers.manage')
) AS t(k)
ON CONFLICT DO NOTHING;

-- Waiter
INSERT INTO public.role_permissions (tenant_id, role_kind, builtin_role, permission_key)
SELECT NULL, 'builtin', 'waiter'::public.app_role, k FROM (VALUES
  ('dashboard.view'),('pos.view'),('pos.create_sale'),('pos.hold'),('products.view'),('customers.view')
) AS t(k)
ON CONFLICT DO NOTHING;

-- Kitchen
INSERT INTO public.role_permissions (tenant_id, role_kind, builtin_role, permission_key)
SELECT NULL, 'builtin', 'kitchen'::public.app_role, k FROM (VALUES
  ('dashboard.view'),('pos.view'),('products.view')
) AS t(k)
ON CONFLICT DO NOTHING;

-- 16) Seed a Default company per existing tenant (idempotent)
INSERT INTO public.companies (tenant_id, name, is_active)
SELECT t.id, t.name, true FROM public.tenants t
WHERE NOT EXISTS (SELECT 1 FROM public.companies c WHERE c.tenant_id = t.id)
ON CONFLICT DO NOTHING;

-- 17) Backfill profiles.email from auth.users (safe, one-time)
UPDATE public.profiles p
SET email = u.email
FROM auth.users u
WHERE p.id = u.id AND (p.email IS NULL OR p.email = '');

-- 18) Backfill profiles.status from is_active
UPDATE public.profiles
SET status = CASE WHEN is_active THEN 'active'::public.account_status ELSE 'suspended'::public.account_status END
WHERE status IS NULL;

-- 19) updated_at trigger for new tables
CREATE OR REPLACE FUNCTION public.set_updated_at()
RETURNS trigger LANGUAGE plpgsql SET search_path = public AS $$
BEGIN NEW.updated_at = now(); RETURN NEW; END $$;

DO $$ BEGIN
  CREATE TRIGGER trg_companies_updated BEFORE UPDATE ON public.companies FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN
  CREATE TRIGGER trg_departments_updated BEFORE UPDATE ON public.departments FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN
  CREATE TRIGGER trg_job_titles_updated BEFORE UPDATE ON public.job_titles FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN
  CREATE TRIGGER trg_employment_types_updated BEFORE UPDATE ON public.employment_types FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

-- 20) Clone role permissions helper
CREATE OR REPLACE FUNCTION public.clone_role_permissions(
  _tenant_id UUID,
  _dst_custom_role_id UUID,
  _src_builtin public.app_role DEFAULT NULL,
  _src_custom_role_id UUID DEFAULT NULL
) RETURNS INTEGER
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE v_count INTEGER;
BEGIN
  IF _src_builtin IS NOT NULL THEN
    INSERT INTO public.role_permissions (tenant_id, role_kind, custom_role_id, permission_key)
    SELECT _tenant_id, 'custom', _dst_custom_role_id, permission_key
    FROM public.role_permissions
    WHERE role_kind = 'builtin' AND builtin_role = _src_builtin AND (tenant_id IS NULL OR tenant_id = _tenant_id)
    ON CONFLICT DO NOTHING;
  ELSIF _src_custom_role_id IS NOT NULL THEN
    INSERT INTO public.role_permissions (tenant_id, role_kind, custom_role_id, permission_key)
    SELECT _tenant_id, 'custom', _dst_custom_role_id, permission_key
    FROM public.role_permissions
    WHERE role_kind = 'custom' AND custom_role_id = _src_custom_role_id
    ON CONFLICT DO NOTHING;
  END IF;
  GET DIAGNOSTICS v_count = ROW_COUNT;
  RETURN v_count;
END $$;

-- 21) Audit trigger extensions for critical tables
DO $$ BEGIN
  CREATE TRIGGER trg_audit_user_roles AFTER INSERT OR UPDATE OR DELETE ON public.user_roles
    FOR EACH ROW EXECUTE FUNCTION public.log_audit_change();
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN
  CREATE TRIGGER trg_audit_user_permission_overrides AFTER INSERT OR UPDATE OR DELETE ON public.user_permission_overrides
    FOR EACH ROW EXECUTE FUNCTION public.log_audit_change();
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN
  CREATE TRIGGER trg_audit_custom_roles AFTER INSERT OR UPDATE OR DELETE ON public.custom_roles
    FOR EACH ROW EXECUTE FUNCTION public.log_audit_change();
EXCEPTION WHEN duplicate_object THEN NULL; END $$;


-- =====================================================================

-- SOURCE MIGRATION: 20261111000000_security_phase_1_hardening.sql
-- =====================================================================

-- Security hardening phase 1.
-- Additive migration: does not rewrite or delete historical migrations.
-- Apply only after the complete existing Supabase migration chain.

BEGIN;

-- 1) A tenant owner may bootstrap their own owner role, but cannot claim
-- owner privileges in an unrelated tenant.
DROP POLICY IF EXISTS "User bootstraps own owner role" ON public.user_roles;
CREATE POLICY "Tenant owner bootstraps own owner role"
  ON public.user_roles
  FOR INSERT
  TO authenticated
  WITH CHECK (
    user_id = auth.uid()
    AND role = 'owner'
    AND EXISTS (
      SELECT 1
      FROM public.tenants t
      WHERE t.id = tenant_id
        AND t.owner_id = auth.uid()
    )
  );

-- 2) A profile owner may edit public profile fields only. Administrative
-- fields (tenant, branch, status, activation, approval, employment data,
-- security metadata) remain writable only by trusted server-side operations.
REVOKE UPDATE ON TABLE public.profiles FROM authenticated;
GRANT UPDATE (full_name, username, phone, avatar_url)
  ON TABLE public.profiles TO authenticated;

-- 3) Prevent a requester from approving/rejecting their own leave request,
-- even if another permissive UPDATE policy exists. Service-role workflows
-- (auth.uid() IS NULL) remain available to trusted server-side code.
CREATE OR REPLACE FUNCTION public.prevent_leave_self_approval()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF auth.uid() IS NOT NULL
     AND (
       OLD.created_by = auth.uid()
       OR EXISTS (
         SELECT 1
           FROM public.employees e
          WHERE e.id = OLD.employee_id
            AND e.user_id = auth.uid()
       )
     )
     AND (
       NEW.status IS DISTINCT FROM OLD.status
       OR NEW.created_by IS DISTINCT FROM OLD.created_by
       OR NEW.employee_id IS DISTINCT FROM OLD.employee_id
       OR NEW.tenant_id IS DISTINCT FROM OLD.tenant_id
       OR NEW.approved_by IS DISTINCT FROM OLD.approved_by
       OR NEW.approved_at IS DISTINCT FROM OLD.approved_at
       OR NEW.rejection_reason IS DISTINCT FROM OLD.rejection_reason
     )
  THEN
    RAISE EXCEPTION 'لا يمكنك اعتماد أو تغيير حالة طلب الإجازة الخاص بك'
      USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_prevent_leave_self_approval ON public.leave_requests;
CREATE TRIGGER trg_prevent_leave_self_approval
  BEFORE UPDATE ON public.leave_requests
  FOR EACH ROW
  EXECUTE FUNCTION public.prevent_leave_self_approval();

-- 4) Make first-super-owner bootstrap atomic. The caller must additionally
-- be allow-listed by the server environment variable
-- INITIAL_SUPER_OWNER_USER_ID. The RPC itself is executable only by service_role.
CREATE OR REPLACE FUNCTION public.bootstrap_first_super_owner(_user_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF _user_id IS NULL THEN
    RAISE EXCEPTION 'User id is required' USING ERRCODE = '22004';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext('public.super_owners.first_bootstrap'));

  IF EXISTS (SELECT 1 FROM public.super_owners LIMIT 1) THEN
    RAISE EXCEPTION 'Initial super owner has already been configured'
      USING ERRCODE = '42501';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM auth.users WHERE id = _user_id) THEN
    RAISE EXCEPTION 'The requested auth user does not exist'
      USING ERRCODE = '23503';
  END IF;

  INSERT INTO public.super_owners (user_id, granted_by, notes)
  VALUES (_user_id, _user_id, 'Initial super owner bootstrap');
END;
$$;

REVOKE ALL ON FUNCTION public.bootstrap_first_super_owner(uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.bootstrap_first_super_owner(uuid) FROM anon;
REVOKE ALL ON FUNCTION public.bootstrap_first_super_owner(uuid) FROM authenticated;
GRANT EXECUTE ON FUNCTION public.bootstrap_first_super_owner(uuid) TO service_role;

COMMIT;

-- SOURCE MIGRATION: 20261111000001_payroll_atomic_rejection.sql
-- =====================================================================

-- Atomic payroll rejection and explicit rejected state.
BEGIN;

DO $$
DECLARE
  constraint_row record;
BEGIN
  FOR constraint_row IN
    SELECT conname
    FROM pg_constraint
    WHERE conrelid = 'public.payroll_runs'::regclass
      AND contype = 'c'
      AND pg_get_constraintdef(oid) ILIKE '%status%'
  LOOP
    EXECUTE format(
      'ALTER TABLE public.payroll_runs DROP CONSTRAINT %I',
      constraint_row.conname
    );
  END LOOP;
END;
$$;

ALTER TABLE public.payroll_runs
  ADD CONSTRAINT payroll_runs_status_check
  CHECK (status IN ('draft', 'approved', 'paid', 'cancelled', 'rejected'))
  NOT VALID;

ALTER TABLE public.payroll_runs
  VALIDATE CONSTRAINT payroll_runs_status_check;

CREATE OR REPLACE FUNCTION public.reject_payroll_run(
  _run_id uuid,
  _tenant_id uuid,
  _reason text,
  _actor_id uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  locked_run public.payroll_runs%ROWTYPE;
BEGIN
  IF _reason IS NULL OR length(btrim(_reason)) = 0 OR length(_reason) > 500 THEN
    RAISE EXCEPTION 'A rejection reason between 1 and 500 characters is required'
      USING ERRCODE = '22023';
  END IF;

  SELECT *
    INTO locked_run
    FROM public.payroll_runs
   WHERE id = _run_id
     AND tenant_id = _tenant_id
   FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Payroll run not found in the requested tenant'
      USING ERRCODE = 'P0002';
  END IF;

  IF locked_run.status NOT IN ('draft', 'approved') THEN
    RAISE EXCEPTION 'Only draft or approved payroll runs can be rejected'
      USING ERRCODE = '55000';
  END IF;

  UPDATE public.bonuses
     SET payroll_item_id = NULL
   WHERE payroll_item_id IN (
     SELECT id FROM public.payroll_items WHERE payroll_run_id = _run_id
   );

  UPDATE public.deductions
     SET payroll_item_id = NULL
   WHERE payroll_item_id IN (
     SELECT id FROM public.payroll_items WHERE payroll_run_id = _run_id
   );

  DELETE FROM public.payroll_items
   WHERE payroll_run_id = _run_id
     AND tenant_id = _tenant_id;

  UPDATE public.payroll_runs
     SET status = 'rejected',
         rejection_reason = _reason,
         rejected_by = _actor_id,
         rejected_at = now(),
         total_gross = 0,
         total_net = 0,
         total_bonuses = 0,
         total_deductions = 0,
         updated_at = now()
   WHERE id = _run_id
     AND tenant_id = _tenant_id;
END;
$$;

REVOKE ALL ON FUNCTION public.reject_payroll_run(uuid, uuid, text, uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.reject_payroll_run(uuid, uuid, text, uuid) FROM anon;
REVOKE ALL ON FUNCTION public.reject_payroll_run(uuid, uuid, text, uuid) FROM authenticated;
GRANT EXECUTE ON FUNCTION public.reject_payroll_run(uuid, uuid, text, uuid) TO service_role;

COMMIT;


-- =====================================================================

-- SOURCE MIGRATION: 20261111000002_user_role_atomicity.sql
-- =====================================================================

-- Keep role assignment and branch transfer synchronized in one transaction.
BEGIN;

CREATE OR REPLACE FUNCTION public.replace_user_role_in_tenant(
  _user_id uuid,
  _tenant_id uuid,
  _role public.app_role,
  _branch_id uuid,
  _actor_id uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  PERFORM 1
    FROM public.user_roles
   WHERE user_id = _user_id
     AND tenant_id = _tenant_id
   FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Target user does not belong to this tenant'
      USING ERRCODE = 'P0002';
  END IF;

  IF _branch_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.branches
     WHERE id = _branch_id AND tenant_id = _tenant_id
  ) THEN
    RAISE EXCEPTION 'Branch does not belong to the requested tenant'
      USING ERRCODE = '23503';
  END IF;

  DELETE FROM public.user_roles
   WHERE user_id = _user_id AND tenant_id = _tenant_id;

  INSERT INTO public.user_roles (user_id, tenant_id, role, branch_id, hired_by)
  VALUES (_user_id, _tenant_id, _role, _branch_id, _actor_id);

  UPDATE public.profiles
     SET branch_id = _branch_id
   WHERE id = _user_id
     AND tenant_id = _tenant_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.transfer_user_role_branch(
  _user_role_id uuid,
  _tenant_id uuid,
  _branch_id uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  target_user_id uuid;
  updated_profiles integer;
BEGIN
  SELECT user_id
    INTO target_user_id
    FROM public.user_roles
   WHERE id = _user_role_id
     AND tenant_id = _tenant_id
   FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Role assignment not found in the requested tenant'
      USING ERRCODE = 'P0002';
  END IF;

  IF _branch_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.branches
     WHERE id = _branch_id AND tenant_id = _tenant_id
  ) THEN
    RAISE EXCEPTION 'Branch does not belong to the requested tenant'
      USING ERRCODE = '23503';
  END IF;

  UPDATE public.user_roles
     SET branch_id = _branch_id
   WHERE id = _user_role_id
     AND tenant_id = _tenant_id;

  UPDATE public.profiles
     SET branch_id = _branch_id
   WHERE id = target_user_id
     AND tenant_id = _tenant_id;

  GET DIAGNOSTICS updated_profiles = ROW_COUNT;
  IF updated_profiles = 0 THEN
    RAISE EXCEPTION 'Target profile was not found in the requested tenant'
      USING ERRCODE = 'P0002';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.replace_user_role_in_tenant(uuid, uuid, public.app_role, uuid, uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.replace_user_role_in_tenant(uuid, uuid, public.app_role, uuid, uuid) FROM anon;
REVOKE ALL ON FUNCTION public.replace_user_role_in_tenant(uuid, uuid, public.app_role, uuid, uuid) FROM authenticated;
GRANT EXECUTE ON FUNCTION public.replace_user_role_in_tenant(uuid, uuid, public.app_role, uuid, uuid) TO service_role;

REVOKE ALL ON FUNCTION public.transfer_user_role_branch(uuid, uuid, uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.transfer_user_role_branch(uuid, uuid, uuid) FROM anon;
REVOKE ALL ON FUNCTION public.transfer_user_role_branch(uuid, uuid, uuid) FROM authenticated;
GRANT EXECUTE ON FUNCTION public.transfer_user_role_branch(uuid, uuid, uuid) TO service_role;

COMMIT;


-- =====================================================================

-- SOURCE MIGRATION: 20261111000003_migrate_legacy_drizzle_visibility.sql
-- =====================================================================

-- Bring the legacy Drizzle visibility migration into the Supabase
-- migration chain so clean database rebuilds do not silently omit it.
BEGIN;

CREATE SCHEMA IF NOT EXISTS private;

CREATE OR REPLACE FUNCTION private.is_tenant_member(
  _user_id uuid,
  _tenant_id uuid
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT EXISTS (
    SELECT 1
      FROM public.user_roles
     WHERE user_id = _user_id
       AND tenant_id = _tenant_id
  );
$$;

REVOKE ALL ON FUNCTION private.is_tenant_member(uuid, uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION private.is_tenant_member(uuid, uuid) FROM anon;
GRANT USAGE ON SCHEMA private TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.is_tenant_member(uuid, uuid) TO authenticated, service_role;

ALTER TABLE public.super_owners ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.role_permissions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.permissions ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "View super owners" ON public.super_owners;
CREATE POLICY "View super owners"
  ON public.super_owners
  FOR SELECT
  TO authenticated
  USING (public.is_super_owner(auth.uid()));

DROP POLICY IF EXISTS "View role permissions" ON public.role_permissions;
CREATE POLICY "View role permissions"
  ON public.role_permissions
  FOR SELECT
  TO authenticated
  USING (
    public.is_super_owner(auth.uid())
    OR tenant_id IS NULL
    OR private.is_tenant_member(auth.uid(), tenant_id)
  );

DROP POLICY IF EXISTS "View permissions" ON public.permissions;
CREATE POLICY "View permissions"
  ON public.permissions
  FOR SELECT
  TO authenticated
  USING (
    public.is_super_owner(auth.uid())
    OR EXISTS (
      SELECT 1
        FROM public.profiles p
       WHERE p.id = auth.uid()
         AND p.tenant_id IS NOT NULL
    )
  );

COMMIT;


-- =====================================================================

-- SOURCE MIGRATION: 20261111000004_atomic_pos_checkout.sql
-- =====================================================================

-- Atomic POS checkout: server-derived prices/tax/totals, session validation,
-- invoice number serialization, sale items, stock triggers, and payment commit
-- as one PostgreSQL transaction.
BEGIN;

CREATE OR REPLACE FUNCTION public.assign_invoice_no()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  next_no integer;
BEGIN
  -- Lock the branch row so two concurrent checkouts cannot allocate the same
  -- MAX(invoice_no) + 1 value for this branch.
  PERFORM 1
    FROM public.branches
   WHERE id = NEW.branch_id
     AND tenant_id = NEW.tenant_id
   FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Branch does not belong to the sale tenant'
      USING ERRCODE = '23503';
  END IF;

  IF NEW.invoice_no IS NULL OR NEW.invoice_no = 0 THEN
    SELECT COALESCE(MAX(invoice_no), 0) + 1
      INTO next_no
      FROM public.sales
     WHERE branch_id = NEW.branch_id;
    NEW.invoice_no := next_no;
  END IF;

  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.create_sale_with_items(
  _tenant_id uuid,
  _branch_id uuid,
  _cashier_id uuid,
  _session_id uuid,
  _discount numeric,
  _payment_method public.payment_method,
  _items jsonb
)
RETURNS public.sales
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_tax_rate numeric(5,2);
  v_subtotal numeric(12,2) := 0;
  v_discount numeric(12,2);
  v_taxable numeric(12,2);
  v_tax_amount numeric(12,2);
  v_total numeric(12,2);
  v_item jsonb;
  v_product public.products%ROWTYPE;
  v_product_id uuid;
  v_quantity numeric(12,3);
  v_sale public.sales%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL OR auth.uid() <> _cashier_id THEN
    RAISE EXCEPTION 'Authenticated cashier identity mismatch'
      USING ERRCODE = '42501';
  END IF;

  IF NOT private.can_access_branch(auth.uid(), _tenant_id, _branch_id) THEN
    RAISE EXCEPTION 'You cannot create sales in this branch'
      USING ERRCODE = '42501';
  END IF;

  IF NOT EXISTS (
    SELECT 1
      FROM public.cash_sessions cs
     WHERE cs.id = _session_id
       AND cs.tenant_id = _tenant_id
       AND cs.branch_id = _branch_id
       AND cs.cashier_id = _cashier_id
       AND cs.status = 'open'
  ) THEN
    RAISE EXCEPTION 'An open cashier session for this branch is required'
      USING ERRCODE = '55000';
  END IF;

  IF jsonb_typeof(_items) <> 'array'
     OR jsonb_array_length(_items) = 0
     OR jsonb_array_length(_items) > 300 THEN
    RAISE EXCEPTION 'Sale must contain between 1 and 300 items'
      USING ERRCODE = '22023';
  END IF;

  SELECT tax_rate
    INTO v_tax_rate
    FROM public.tenants
   WHERE id = _tenant_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Tenant not found'
      USING ERRCODE = 'P0002';
  END IF;

  -- First pass: validate every product and calculate subtotal from the
  -- database's current sale_price. Client-supplied prices are never trusted.
  FOR v_item IN
    SELECT value FROM jsonb_array_elements(_items)
     ORDER BY (value->>'product_id')::uuid
  LOOP
    v_product_id := (v_item->>'product_id')::uuid;
    v_quantity := (v_item->>'quantity')::numeric;

    IF v_quantity IS NULL OR v_quantity <= 0 OR v_quantity > 999999.999 THEN
      RAISE EXCEPTION 'Invalid item quantity'
        USING ERRCODE = '22023';
    END IF;

    SELECT *
      INTO v_product
      FROM public.products
     WHERE id = v_product_id
       AND tenant_id = _tenant_id
       AND is_active = true
     FOR UPDATE;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Product is unavailable or belongs to another tenant'
        USING ERRCODE = '23503';
    END IF;

    v_subtotal := v_subtotal + round(v_product.sale_price * v_quantity, 2);
  END LOOP;

  v_discount := COALESCE(_discount, 0);
  IF v_discount < 0 OR v_discount > v_subtotal THEN
    RAISE EXCEPTION 'Discount must be between zero and the subtotal'
      USING ERRCODE = '22023';
  END IF;

  v_taxable := greatest(v_subtotal - v_discount, 0);
  v_tax_amount := round(v_taxable * (v_tax_rate / 100), 2);
  v_total := round(v_taxable + v_tax_amount, 2);

  INSERT INTO public.sales (
    tenant_id, branch_id, cashier_id, session_id, invoice_no,
    subtotal, discount, tax_amount, total, payment_method
  )
  VALUES (
    _tenant_id, _branch_id, _cashier_id, _session_id, 0,
    v_subtotal, v_discount, v_tax_amount, v_total, _payment_method
  )
  RETURNING * INTO v_sale;

  -- Second pass: persist authoritative item snapshots. Existing stock
  -- triggers run inside this same transaction and roll everything back if
  -- any inventory write fails.
  FOR v_item IN
    SELECT value FROM jsonb_array_elements(_items)
     ORDER BY (value->>'product_id')::uuid
  LOOP
    v_product_id := (v_item->>'product_id')::uuid;
    v_quantity := (v_item->>'quantity')::numeric;

    SELECT *
      INTO v_product
      FROM public.products
     WHERE id = v_product_id
       AND tenant_id = _tenant_id
       AND is_active = true
     FOR UPDATE;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Product became unavailable during checkout'
        USING ERRCODE = '23503';
    END IF;

    INSERT INTO public.sale_items (
      tenant_id, sale_id, product_id, product_name,
      quantity, unit_price, tax_rate, line_total
    )
    VALUES (
      _tenant_id, v_sale.id, v_product.id, v_product.name,
      v_quantity, v_product.sale_price, v_tax_rate,
      round(v_product.sale_price * v_quantity, 2)
    );
  END LOOP;

  INSERT INTO public.payments (tenant_id, sale_id, method, amount)
  VALUES (_tenant_id, v_sale.id, _payment_method, v_total);

  RETURN v_sale;
END;
$$;

REVOKE ALL ON FUNCTION public.create_sale_with_items(
  uuid, uuid, uuid, uuid, numeric, public.payment_method, jsonb
) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.create_sale_with_items(
  uuid, uuid, uuid, uuid, numeric, public.payment_method, jsonb
) FROM anon;
REVOKE ALL ON FUNCTION public.create_sale_with_items(
  uuid, uuid, uuid, uuid, numeric, public.payment_method, jsonb
) FROM authenticated;
GRANT EXECUTE ON FUNCTION public.create_sale_with_items(
  uuid, uuid, uuid, uuid, numeric, public.payment_method, jsonb
) TO authenticated;

COMMIT;

-- SOURCE MIGRATION: 20261111000005_atomic_purchases_inventory_cash.sql
-- =====================================================================

-- Atomic purchase receiving, inventory adjustments, and cash-session closing.
BEGIN;

-- Centralize stock writes and enforce product/branch tenant consistency.
CREATE OR REPLACE FUNCTION public.apply_stock_change(
  _tenant_id uuid,
  _product_id uuid,
  _branch_id uuid,
  _delta numeric
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  PERFORM 1
    FROM public.products
   WHERE id = _product_id
     AND tenant_id = _tenant_id
   FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Product does not belong to the requested tenant'
      USING ERRCODE = '23503';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.branches
     WHERE id = _branch_id AND tenant_id = _tenant_id
  ) THEN
    RAISE EXCEPTION 'Branch does not belong to the requested tenant'
      USING ERRCODE = '23503';
  END IF;

  INSERT INTO public.inventory (tenant_id, product_id, branch_id, quantity, updated_at)
  VALUES (_tenant_id, _product_id, _branch_id, _delta, now())
  ON CONFLICT (product_id, branch_id) DO UPDATE
    SET quantity = public.inventory.quantity + EXCLUDED.quantity,
        updated_at = now();
END;
$$;

CREATE OR REPLACE FUNCTION public.create_purchase_with_items(
  _tenant_id uuid,
  _branch_id uuid,
  _user_id uuid,
  _supplier_id uuid,
  _reference text,
  _notes text,
  _items jsonb
)
RETURNS public.purchases
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_item jsonb;
  v_product_id uuid;
  v_quantity numeric(14,3);
  v_cost_price numeric(12,2);
  v_line_total numeric(12,2);
  v_total numeric(12,2) := 0;
  v_purchase public.purchases%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL OR auth.uid() <> _user_id THEN
    RAISE EXCEPTION 'Authenticated purchaser identity mismatch'
      USING ERRCODE = '42501';
  END IF;

  IF NOT (
    private.is_tenant_admin(auth.uid(), _tenant_id)
    OR EXISTS (
      SELECT 1 FROM public.user_roles
       WHERE user_id = auth.uid()
         AND tenant_id = _tenant_id
         AND role = 'warehouse'
         AND (branch_id IS NULL OR branch_id = _branch_id)
    )
  )
  THEN
    RAISE EXCEPTION 'You cannot receive purchases in this branch'
      USING ERRCODE = '42501';
  END IF;

  IF _supplier_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.suppliers
     WHERE id = _supplier_id AND tenant_id = _tenant_id
  ) THEN
    RAISE EXCEPTION 'Supplier does not belong to the requested tenant'
      USING ERRCODE = '23503';
  END IF;

  IF jsonb_typeof(_items) <> 'array'
     OR jsonb_array_length(_items) = 0
     OR jsonb_array_length(_items) > 300 THEN
    RAISE EXCEPTION 'Purchase must contain between 1 and 300 items'
      USING ERRCODE = '22023';
  END IF;

  -- Validate all products and calculate the total server-side.
  FOR v_item IN
    SELECT value FROM jsonb_array_elements(_items)
     ORDER BY (value->>'product_id')::uuid
  LOOP
    v_product_id := (v_item->>'product_id')::uuid;
    v_quantity := (v_item->>'quantity')::numeric;
    v_cost_price := (v_item->>'cost_price')::numeric;

    IF v_quantity IS NULL OR v_quantity <= 0 OR v_quantity > 999999.999
       OR v_cost_price IS NULL OR v_cost_price < 0
    THEN
      RAISE EXCEPTION 'Invalid purchase quantity or cost price'
        USING ERRCODE = '22023';
    END IF;

    PERFORM 1
      FROM public.products
     WHERE id = v_product_id
       AND tenant_id = _tenant_id
       AND is_active = true
     FOR UPDATE;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Purchase product is unavailable or belongs to another tenant'
        USING ERRCODE = '23503';
    END IF;

    v_line_total := round(v_quantity * v_cost_price, 2);
    v_total := v_total + v_line_total;
  END LOOP;

  INSERT INTO public.purchases (
    tenant_id, branch_id, supplier_id, user_id,
    reference, notes, total, status
  )
  VALUES (
    _tenant_id, _branch_id, _supplier_id, _user_id,
    NULLIF(btrim(_reference), ''), NULLIF(btrim(_notes), ''),
    round(v_total, 2), 'received'
  )
  RETURNING * INTO v_purchase;

  -- Existing purchase-item trigger updates inventory and records the stock
  -- transaction in this same database transaction.
  FOR v_item IN
    SELECT value FROM jsonb_array_elements(_items)
     ORDER BY (value->>'product_id')::uuid
  LOOP
    v_product_id := (v_item->>'product_id')::uuid;
    v_quantity := (v_item->>'quantity')::numeric;
    v_cost_price := (v_item->>'cost_price')::numeric;

    INSERT INTO public.purchase_items (
      tenant_id, purchase_id, product_id, quantity, cost_price, line_total
    )
    VALUES (
      _tenant_id, v_purchase.id, v_product_id, v_quantity, v_cost_price,
      round(v_quantity * v_cost_price, 2)
    );
  END LOOP;

  RETURN v_purchase;
END;
$$;

CREATE OR REPLACE FUNCTION public.adjust_inventory_balance(
  _tenant_id uuid,
  _product_id uuid,
  _branch_id uuid,
  _target_quantity numeric,
  _reason text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_current numeric(14,3);
  v_delta numeric(14,3);
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  IF _target_quantity IS NULL OR _target_quantity < 0 OR _target_quantity > 999999999
  THEN
    RAISE EXCEPTION 'Target inventory quantity is invalid'
      USING ERRCODE = '22023';
  END IF;

  IF NOT (
    private.is_tenant_admin(auth.uid(), _tenant_id)
    OR EXISTS (
      SELECT 1 FROM public.user_roles
       WHERE user_id = auth.uid()
         AND tenant_id = _tenant_id
         AND role = 'warehouse'
         AND (branch_id IS NULL OR branch_id = _branch_id)
    )
  )
  THEN
    RAISE EXCEPTION 'You cannot adjust inventory in this branch'
      USING ERRCODE = '42501';
  END IF;

  -- Lock the product row to serialize manual adjustments with stock triggers.
  PERFORM 1
    FROM public.products
   WHERE id = _product_id
     AND tenant_id = _tenant_id
     AND is_active = true
   FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Product does not belong to the requested tenant'
      USING ERRCODE = '23503';
  END IF;

  SELECT quantity
    INTO v_current
    FROM public.inventory
   WHERE tenant_id = _tenant_id
     AND product_id = _product_id
     AND branch_id = _branch_id
   FOR UPDATE;

  IF NOT FOUND THEN
    v_current := 0;
  END IF;

  v_delta := _target_quantity - v_current;

  IF v_delta <> 0 THEN
    PERFORM public.apply_stock_change(_tenant_id, _product_id, _branch_id, v_delta);

    INSERT INTO public.inventory_transactions (
      tenant_id, product_id, branch_id, user_id,
      txn_type, quantity, reason
    )
    VALUES (
      _tenant_id, _product_id, _branch_id, auth.uid(),
      'adjust', v_delta, COALESCE(NULLIF(btrim(_reason), ''), 'تعديل يدوي')
    );
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.close_cash_session(
  _session_id uuid,
  _closing_balance numeric
)
RETURNS public.cash_sessions
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_session public.cash_sessions%ROWTYPE;
  v_expected numeric(12,2);
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  IF _closing_balance IS NULL OR _closing_balance < 0 THEN
    RAISE EXCEPTION 'Closing balance must be zero or greater'
      USING ERRCODE = '22023';
  END IF;

  SELECT *
    INTO v_session
    FROM public.cash_sessions
   WHERE id = _session_id
   FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Cash session not found' USING ERRCODE = 'P0002';
  END IF;

  IF v_session.status <> 'open' THEN
    RAISE EXCEPTION 'Cash session is already closed'
      USING ERRCODE = '55000';
  END IF;

  IF auth.uid() <> v_session.cashier_id
     AND NOT private.is_tenant_admin(auth.uid(), v_session.tenant_id)
  THEN
    RAISE EXCEPTION 'You cannot close this cashier session'
      USING ERRCODE = '42501';
  END IF;

  SELECT round(
    v_session.opening_balance
    + COALESCE(sum(p.amount), 0),
    2
  )
    INTO v_expected
    FROM public.payments p
    JOIN public.sales s ON s.id = p.sale_id
   WHERE s.session_id = v_session.id
     AND s.tenant_id = v_session.tenant_id
     AND s.status = 'completed'
     AND p.method = 'cash';

  UPDATE public.cash_sessions
     SET status = 'closed',
         closing_balance = _closing_balance,
         expected_cash = v_expected,
         cash_difference = round(_closing_balance - v_expected, 2),
         closed_at = now(),
         updated_at = now()
   WHERE id = v_session.id
   RETURNING * INTO v_session;

  RETURN v_session;
END;
$$;

REVOKE ALL ON FUNCTION public.create_purchase_with_items(uuid, uuid, uuid, uuid, text, text, jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.create_purchase_with_items(uuid, uuid, uuid, uuid, text, text, jsonb) FROM anon;
REVOKE ALL ON FUNCTION public.create_purchase_with_items(uuid, uuid, uuid, uuid, text, text, jsonb) FROM authenticated;
GRANT EXECUTE ON FUNCTION public.create_purchase_with_items(uuid, uuid, uuid, uuid, text, text, jsonb) TO authenticated;

REVOKE ALL ON FUNCTION public.adjust_inventory_balance(uuid, uuid, uuid, numeric, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.adjust_inventory_balance(uuid, uuid, uuid, numeric, text) FROM anon;
REVOKE ALL ON FUNCTION public.adjust_inventory_balance(uuid, uuid, uuid, numeric, text) FROM authenticated;
GRANT EXECUTE ON FUNCTION public.adjust_inventory_balance(uuid, uuid, uuid, numeric, text) TO authenticated;

REVOKE ALL ON FUNCTION public.close_cash_session(uuid, numeric) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.close_cash_session(uuid, numeric) FROM anon;
REVOKE ALL ON FUNCTION public.close_cash_session(uuid, numeric) FROM authenticated;
GRANT EXECUTE ON FUNCTION public.close_cash_session(uuid, numeric) TO authenticated;

COMMIT;



-- =====================================================================

-- SOURCE MIGRATION: 20261111000006_audit_login_notification_security.sql
-- =====================================================================

-- Tighten audit and login-history writes; scope notification reads by audience.
BEGIN;

-- Audit entries are created by SECURITY DEFINER audit triggers and trusted
-- service-role workflows only. Authenticated clients cannot forge entries.
REVOKE INSERT ON TABLE public.audit_logs FROM PUBLIC;
REVOKE INSERT ON TABLE public.audit_logs FROM anon;
REVOKE INSERT ON TABLE public.audit_logs FROM authenticated;
DROP POLICY IF EXISTS "audit_logs_insert" ON public.audit_logs;

-- A user may create their own login event, but cannot rewrite its timestamp,
-- IP, device, or logout time after the fact.
REVOKE INSERT, UPDATE ON TABLE public.login_history FROM PUBLIC;
REVOKE INSERT, UPDATE ON TABLE public.login_history FROM anon;
REVOKE INSERT, UPDATE ON TABLE public.login_history FROM authenticated;
DROP POLICY IF EXISTS "login_history_self_write" ON public.login_history;
DROP POLICY IF EXISTS "login_history_self_update" ON public.login_history;

-- Replace tenant-wide notification visibility with audience-aware access.
DROP POLICY IF EXISTS "notifications_read" ON public.notifications;
CREATE POLICY "notifications_read"
  ON public.notifications
  FOR SELECT
  TO authenticated
  USING (
    public.is_super_owner(auth.uid())
    OR (
      tenant_id IS NOT NULL
      AND (
        audience_type = 'all'
        AND private.is_tenant_member(auth.uid(), tenant_id)
        OR audience_type IN ('owner', 'manager')
        AND public.user_has_role_in_tenant(auth.uid(), tenant_id, ARRAY[audience_type])
        OR audience_type = 'user'
        AND audience_id = auth.uid()
        OR audience_type = 'branch'
        AND EXISTS (
          SELECT 1
            FROM public.user_roles ur
           WHERE ur.user_id = auth.uid()
             AND ur.tenant_id = notifications.tenant_id
             AND (
               ur.branch_id = notifications.audience_id
               OR (ur.branch_id IS NULL AND ur.role IN ('owner', 'manager'))
             )
        )
        OR audience_type = 'department'
        AND EXISTS (
          SELECT 1
            FROM public.user_roles ur
           WHERE ur.user_id = auth.uid()
             AND ur.tenant_id = notifications.tenant_id
             AND (
               ur.department_id = notifications.audience_id
               OR ur.role IN ('owner', 'manager')
             )
        )
      )
    )
  );

-- Per-user read receipts. Keep legacy notifications.read_at untouched for
-- compatibility, but use this table for all new per-user read state.
CREATE TABLE IF NOT EXISTS public.notification_reads (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  notification_id uuid NOT NULL REFERENCES public.notifications(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  read_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (notification_id, user_id)
);

CREATE INDEX IF NOT EXISTS idx_notification_reads_user
  ON public.notification_reads(user_id, read_at DESC);

GRANT SELECT, INSERT ON public.notification_reads TO authenticated;
REVOKE UPDATE ON TABLE public.notification_reads FROM authenticated;
GRANT UPDATE (read_at) ON TABLE public.notification_reads TO authenticated;
GRANT ALL ON public.notification_reads TO service_role;
ALTER TABLE public.notification_reads ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users read own notification receipts" ON public.notification_reads;
CREATE POLICY "Users read own notification receipts"
  ON public.notification_reads
  FOR SELECT
  TO authenticated
  USING (user_id = auth.uid());

DROP POLICY IF EXISTS "Users create own notification receipts" ON public.notification_reads;
CREATE POLICY "Users create own notification receipts"
  ON public.notification_reads
  FOR INSERT
  TO authenticated
  WITH CHECK (
    user_id = auth.uid()
    AND EXISTS (
      SELECT 1
        FROM public.notifications n
       WHERE n.id = notification_id
    )
  );

DROP POLICY IF EXISTS "Users update own notification receipts" ON public.notification_reads;
CREATE POLICY "Users update own notification receipts"
  ON public.notification_reads
  FOR UPDATE
  TO authenticated
  USING (user_id = auth.uid())
  WITH CHECK (user_id = auth.uid());

COMMIT;


-- =====================================================================

-- SOURCE MIGRATION: 20261111000007_atomic_tenant_onboarding.sql
-- =====================================================================

-- Atomic and ownership-verified first tenant onboarding.
BEGIN;

CREATE OR REPLACE FUNCTION public.create_tenant_with_owner(
  _name text,
  _currency text,
  _tax_rate numeric
)
RETURNS public.tenants
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_tenant public.tenants%ROWTYPE;
  v_profile_rows integer;
  v_name text := btrim(COALESCE(_name, ''));
  v_currency text := upper(btrim(COALESCE(_currency, '')));
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  IF length(v_name) < 2 OR length(v_name) > 100 THEN
    RAISE EXCEPTION 'Tenant name must contain 2 to 100 characters'
      USING ERRCODE = '22023';
  END IF;

  IF v_currency !~ '^[A-Z]{3,5}$' THEN
    RAISE EXCEPTION 'Currency code must contain 3 to 5 uppercase letters'
      USING ERRCODE = '22023';
  END IF;

  IF _tax_rate IS NULL OR _tax_rate < 0 OR _tax_rate > 100 THEN
    RAISE EXCEPTION 'Tax rate must be between 0 and 100'
      USING ERRCODE = '22023';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.user_roles WHERE user_id = v_user_id
  ) THEN
    RAISE EXCEPTION 'This account already belongs to a tenant'
      USING ERRCODE = '23505';
  END IF;

  INSERT INTO public.tenants (name, currency, tax_rate, owner_id)
  VALUES (v_name, v_currency, _tax_rate, v_user_id)
  RETURNING * INTO v_tenant;

  INSERT INTO public.user_roles (user_id, tenant_id, role)
  VALUES (v_user_id, v_tenant.id, 'owner');

  UPDATE public.profiles
     SET tenant_id = v_tenant.id,
         branch_id = NULL
   WHERE id = v_user_id;

  GET DIAGNOSTICS v_profile_rows = ROW_COUNT;
  IF v_profile_rows = 0 THEN
    RAISE EXCEPTION 'Profile row is missing for the authenticated user'
      USING ERRCODE = 'P0002';
  END IF;

  RETURN v_tenant;
END;
$$;

REVOKE ALL ON FUNCTION public.create_tenant_with_owner(text, text, numeric) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.create_tenant_with_owner(text, text, numeric) FROM anon;
REVOKE ALL ON FUNCTION public.create_tenant_with_owner(text, text, numeric) FROM authenticated;
GRANT EXECUTE ON FUNCTION public.create_tenant_with_owner(text, text, numeric) TO authenticated;

COMMIT;


-- =====================================================================

-- SOURCE MIGRATION: 20261111000008_payroll_period_uniqueness.sql
-- =====================================================================

-- Enforce one payroll run per tenant, period, and branch.
-- Separate partial indexes are required because NULL branch_id values do not
-- compare equal in ordinary PostgreSQL unique constraints.
BEGIN;

CREATE UNIQUE INDEX IF NOT EXISTS uq_payroll_runs_tenant_branch_period
  ON public.payroll_runs (tenant_id, branch_id, period_year, period_month)
  WHERE branch_id IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS uq_payroll_runs_tenant_unbranched_period
  ON public.payroll_runs (tenant_id, period_year, period_month)
  WHERE branch_id IS NULL;

COMMIT;


-- =====================================================================

-- SOURCE MIGRATION: 20261111000009_secure_custom_role_clone.sql
-- =====================================================================

-- Lock down custom-role permission cloning. The application invokes this
-- SECURITY DEFINER helper only through its trusted service-role server action.
BEGIN;

CREATE OR REPLACE FUNCTION public.clone_role_permissions(
  _tenant_id uuid,
  _dst_custom_role_id uuid,
  _src_builtin public.app_role DEFAULT NULL,
  _src_custom_role_id uuid DEFAULT NULL
)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_count integer;
BEGIN
  IF _tenant_id IS NULL OR _dst_custom_role_id IS NULL THEN
    RAISE EXCEPTION 'Tenant and destination custom role are required'
      USING ERRCODE = '22023';
  END IF;

  IF (_src_builtin IS NULL AND _src_custom_role_id IS NULL)
     OR (_src_builtin IS NOT NULL AND _src_custom_role_id IS NOT NULL) THEN
    RAISE EXCEPTION 'Provide exactly one permission source'
      USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.custom_roles
     WHERE id = _dst_custom_role_id
       AND tenant_id = _tenant_id
  ) THEN
    RAISE EXCEPTION 'Destination custom role does not belong to the tenant'
      USING ERRCODE = '23503';
  END IF;

  IF _src_custom_role_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.custom_roles
     WHERE id = _src_custom_role_id
       AND tenant_id = _tenant_id
  ) THEN
    RAISE EXCEPTION 'Source custom role does not belong to the tenant'
      USING ERRCODE = '23503';
  END IF;

  IF _src_builtin IS NOT NULL THEN
    INSERT INTO public.role_permissions (
      tenant_id, role_kind, custom_role_id, permission_key
    )
    SELECT
      _tenant_id, 'custom', _dst_custom_role_id, permission_key
    FROM public.role_permissions
    WHERE role_kind = 'builtin'
      AND builtin_role = _src_builtin
      AND (tenant_id IS NULL OR tenant_id = _tenant_id)
    ON CONFLICT DO NOTHING;
  ELSE
    INSERT INTO public.role_permissions (
      tenant_id, role_kind, custom_role_id, permission_key
    )
    SELECT
      _tenant_id, 'custom', _dst_custom_role_id, permission_key
    FROM public.role_permissions
    WHERE role_kind = 'custom'
      AND custom_role_id = _src_custom_role_id
      AND tenant_id = _tenant_id
    ON CONFLICT DO NOTHING;
  END IF;

  GET DIAGNOSTICS v_count = ROW_COUNT;
  RETURN v_count;
END;
$$;

REVOKE ALL ON FUNCTION public.clone_role_permissions(uuid, uuid, public.app_role, uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.clone_role_permissions(uuid, uuid, public.app_role, uuid) FROM anon;
REVOKE ALL ON FUNCTION public.clone_role_permissions(uuid, uuid, public.app_role, uuid) FROM authenticated;
GRANT EXECUTE ON FUNCTION public.clone_role_permissions(uuid, uuid, public.app_role, uuid) TO service_role;

COMMIT;


-- =====================================================================

-- SOURCE MIGRATION: 20261111000010_minimize_client_write_privileges.sql
-- =====================================================================

-- Minimize direct client write privileges on authorization tables.
-- All supported mutations now pass through validated server actions or
-- SECURITY DEFINER transactional RPCs.
BEGIN;

REVOKE INSERT ON TABLE public.tenants FROM PUBLIC;
REVOKE INSERT ON TABLE public.tenants FROM anon;
REVOKE INSERT ON TABLE public.tenants FROM authenticated;

REVOKE INSERT ON TABLE public.profiles FROM PUBLIC;
REVOKE INSERT ON TABLE public.profiles FROM anon;
REVOKE INSERT ON TABLE public.profiles FROM authenticated;

-- The tenant's owner_id is a security boundary for first-owner onboarding.
-- Ownership transfer must be implemented as an explicit audited server flow.
CREATE OR REPLACE FUNCTION public.prevent_tenant_owner_id_change()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF auth.uid() IS NOT NULL AND NEW.owner_id IS DISTINCT FROM OLD.owner_id THEN
    RAISE EXCEPTION 'Tenant ownership cannot be changed through a direct client update'
      USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_prevent_tenant_owner_id_change ON public.tenants;
CREATE TRIGGER trg_prevent_tenant_owner_id_change
  BEFORE UPDATE ON public.tenants
  FOR EACH ROW
  EXECUTE FUNCTION public.prevent_tenant_owner_id_change();

REVOKE INSERT, UPDATE, DELETE ON TABLE public.user_roles FROM PUBLIC;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.user_roles FROM anon;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.user_roles FROM authenticated;

REVOKE INSERT, UPDATE, DELETE ON TABLE public.custom_roles FROM PUBLIC;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.custom_roles FROM anon;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.custom_roles FROM authenticated;

REVOKE INSERT, UPDATE, DELETE ON TABLE public.role_permissions FROM PUBLIC;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.role_permissions FROM anon;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.role_permissions FROM authenticated;

COMMIT;

-- SOURCE MIGRATION: 20261111000011_restrict_security_definer_execution.sql
-- =====================================================
-- Migration 32: restrict SECURITY DEFINER execution
-- =====================================================
REVOKE EXECUTE ON FUNCTION public.log_audit_change() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.prevent_leave_self_approval() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.touch_last_login() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.touch_last_login() TO authenticated;
REVOKE EXECUTE ON FUNCTION public.user_has_role_in_tenant(uuid, uuid, text[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.user_has_role_in_tenant(uuid, uuid, text[]) TO authenticated;
REVOKE EXECUTE ON FUNCTION public.was_hired_by(uuid, uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.was_hired_by(uuid, uuid, uuid) TO authenticated;

-- SOURCE MIGRATION: 20261111000012_secure_super_owner_status.sql
-- Migration 20261111000012_secure_super_owner_status.sql
CREATE OR REPLACE FUNCTION public.get_super_owner_status()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
  v_user_id uuid := auth.uid();
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;
  RETURN jsonb_build_object(
    'totalCount', (SELECT count(*)::integer FROM public.super_owners),
    'isSuperOwner', EXISTS (SELECT 1 FROM public.super_owners WHERE user_id = v_user_id)
  );
END;
$$;
REVOKE ALL ON FUNCTION public.get_super_owner_status() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_super_owner_status() TO authenticated;

-- SOURCE MIGRATION: 20261111000013_protect_financial_ledger_writes.sql
-- Protect financial and stock ledgers from direct authenticated/anonymous DML.
REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON TABLE public.sales, public.sale_items, public.payments, public.cash_sessions, public.purchases, public.purchase_items, public.inventory_transactions, public.tenants, public.profiles, public.super_owners FROM anon;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON TABLE public.sales, public.sale_items, public.payments FROM authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON TABLE public.purchases, public.purchase_items, public.inventory_transactions FROM authenticated;
REVOKE UPDATE, DELETE, TRUNCATE ON TABLE public.cash_sessions FROM authenticated;
REVOKE INSERT, DELETE, TRUNCATE ON TABLE public.tenants FROM authenticated;


-- =====================================================================

-- SOURCE MIGRATION: 20261111000014_sale_cost_snapshots_profitability.sql
-- =====================================================================

-- Preserve product acquisition cost at the moment of sale.
-- Historical rows remain NULL: their original cost cannot be reconstructed reliably.
BEGIN;

ALTER TABLE public.sale_items
  ADD COLUMN IF NOT EXISTS cost_price_snapshot numeric(12,2);

COMMENT ON COLUMN public.sale_items.cost_price_snapshot IS
  'Product cost captured at checkout. NULL means historical cost is unknown; never backfill from current product cost.';

CREATE OR REPLACE FUNCTION public.create_sale_with_items(
  _tenant_id uuid,
  _branch_id uuid,
  _cashier_id uuid,
  _session_id uuid,
  _discount numeric,
  _payment_method public.payment_method,
  _items jsonb
)
RETURNS public.sales
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO pg_catalog, public, pg_temp
AS $$
DECLARE
  v_tax_rate numeric(5,2);
  v_subtotal numeric(12,2) := 0;
  v_discount numeric(12,2);
  v_taxable numeric(12,2);
  v_tax_amount numeric(12,2);
  v_total numeric(12,2);
  v_item jsonb;
  v_product public.products%ROWTYPE;
  v_product_id uuid;
  v_quantity numeric(12,3);
  v_sale public.sales%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL OR auth.uid() <> _cashier_id THEN
    RAISE EXCEPTION 'Authenticated cashier identity mismatch'
      USING ERRCODE = '42501';
  END IF;

  IF NOT private.can_access_branch(auth.uid(), _tenant_id, _branch_id) THEN
    RAISE EXCEPTION 'You cannot create sales in this branch'
      USING ERRCODE = '42501';
  END IF;

  IF NOT EXISTS (
    SELECT 1
      FROM public.cash_sessions cs
     WHERE cs.id = _session_id
       AND cs.tenant_id = _tenant_id
       AND cs.branch_id = _branch_id
       AND cs.cashier_id = _cashier_id
       AND cs.status = 'open'
  ) THEN
    RAISE EXCEPTION 'An open cashier session for this branch is required'
      USING ERRCODE = '55000';
  END IF;

  IF jsonb_typeof(_items) <> 'array'
     OR jsonb_array_length(_items) = 0
     OR jsonb_array_length(_items) > 300 THEN
    RAISE EXCEPTION 'Sale must contain between 1 and 300 items'
      USING ERRCODE = '22023';
  END IF;

  SELECT tax_rate
    INTO v_tax_rate
    FROM public.tenants
   WHERE id = _tenant_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Tenant not found'
      USING ERRCODE = 'P0002';
  END IF;

  -- Lock products in a stable order and derive prices/costs from trusted rows.
  FOR v_item IN
    SELECT value FROM jsonb_array_elements(_items)
     ORDER BY (value->>'product_id')::uuid
  LOOP
    v_product_id := (v_item->>'product_id')::uuid;
    v_quantity := (v_item->>'quantity')::numeric;

    IF v_quantity IS NULL OR v_quantity <= 0 OR v_quantity > 999999.999 THEN
      RAISE EXCEPTION 'Invalid item quantity'
        USING ERRCODE = '22023';
    END IF;

    SELECT *
      INTO v_product
      FROM public.products
     WHERE id = v_product_id
       AND tenant_id = _tenant_id
       AND is_active = true
     FOR UPDATE;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Product is unavailable or belongs to another tenant'
        USING ERRCODE = '23503';
    END IF;

    IF v_product.cost_price < 0 OR v_product.sale_price < 0 THEN
      RAISE EXCEPTION 'Product prices cannot be negative'
        USING ERRCODE = '22023';
    END IF;

    v_subtotal := v_subtotal + round(v_product.sale_price * v_quantity, 2);
  END LOOP;

  v_discount := COALESCE(_discount, 0);
  IF v_discount < 0 OR v_discount > v_subtotal THEN
    RAISE EXCEPTION 'Discount must be between zero and the subtotal'
      USING ERRCODE = '22023';
  END IF;

  v_taxable := greatest(v_subtotal - v_discount, 0);
  v_tax_amount := round(v_taxable * (v_tax_rate / 100), 2);
  v_total := round(v_taxable + v_tax_amount, 2);

  INSERT INTO public.sales (
    tenant_id, branch_id, cashier_id, session_id, invoice_no,
    subtotal, discount, tax_amount, total, payment_method
  )
  VALUES (
    _tenant_id, _branch_id, _cashier_id, _session_id, 0,
    v_subtotal, v_discount, v_tax_amount, v_total, _payment_method
  )
  RETURNING * INTO v_sale;

  FOR v_item IN
    SELECT value FROM jsonb_array_elements(_items)
     ORDER BY (value->>'product_id')::uuid
  LOOP
    v_product_id := (v_item->>'product_id')::uuid;
    v_quantity := (v_item->>'quantity')::numeric;

    SELECT *
      INTO v_product
      FROM public.products
     WHERE id = v_product_id
       AND tenant_id = _tenant_id
       AND is_active = true
     FOR UPDATE;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Product became unavailable during checkout'
        USING ERRCODE = '23503';
    END IF;

    INSERT INTO public.sale_items (
      tenant_id, sale_id, product_id, product_name,
      quantity, unit_price, tax_rate, line_total, cost_price_snapshot
    )
    VALUES (
      _tenant_id, v_sale.id, v_product.id, v_product.name,
      v_quantity, v_product.sale_price, v_tax_rate,
      round(v_product.sale_price * v_quantity, 2),
      v_product.cost_price
    );
  END LOOP;

  INSERT INTO public.payments(tenant_id, sale_id, method, amount)
  VALUES (_tenant_id, v_sale.id, _payment_method, v_total);

  RETURN v_sale;
END;
$$;

REVOKE ALL ON FUNCTION public.create_sale_with_items(
  uuid, uuid, uuid, uuid, numeric, public.payment_method, jsonb
) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_sale_with_items(
  uuid, uuid, uuid, uuid, numeric, public.payment_method, jsonb
) TO authenticated, service_role;

CREATE OR REPLACE VIEW public.sales_profitability
WITH (security_invoker = true)
AS
SELECT
  s.id AS sale_id,
  s.tenant_id,
  s.branch_id,
  s.invoice_no,
  s.created_at,
  s.status,
  s.subtotal,
  s.discount,
  (s.subtotal - s.discount) AS net_revenue_before_tax,
  CASE
    WHEN count(si.id) = 0 THEN NULL
    WHEN count(*) FILTER (WHERE si.cost_price_snapshot IS NULL) > 0 THEN NULL
    ELSE sum(si.cost_price_snapshot * si.quantity)
  END AS cost_of_goods_sold,
  CASE
    WHEN count(si.id) = 0 THEN NULL
    WHEN count(*) FILTER (WHERE si.cost_price_snapshot IS NULL) > 0 THEN NULL
    ELSE (s.subtotal - s.discount) - sum(si.cost_price_snapshot * si.quantity)
  END AS gross_profit,
  count(*) FILTER (WHERE si.cost_price_snapshot IS NULL) AS items_with_unknown_cost
FROM public.sales s
LEFT JOIN public.sale_items si
  ON si.sale_id = s.id AND si.tenant_id = s.tenant_id
WHERE s.status = 'completed'
GROUP BY s.id;

COMMENT ON VIEW public.sales_profitability IS
  'Completed-sale gross profitability before operating expenses and tax. Historical rows with unknown item cost return NULL COGS/profit.';

GRANT SELECT ON public.sales_profitability TO authenticated, service_role;

COMMIT;


-- =====================================================================

-- SOURCE MIGRATION: 20261111000015_security_stock_consistency.sql
-- =====================================================================

-- Final security and inventory consistency hardening.
BEGIN;

-- These two helpers are only required by RLS predicates. Moving them out of
-- the exposed public API prevents arbitrary RPC probing while preserving the
-- dependency-bound policies (PostgreSQL tracks function OIDs in expressions).
ALTER FUNCTION public.user_has_role_in_tenant(uuid, uuid, text[]) SET SCHEMA private;
ALTER FUNCTION private.user_has_role_in_tenant(uuid, uuid, text[])
  SET search_path = pg_catalog, public, pg_temp;
REVOKE ALL ON FUNCTION private.user_has_role_in_tenant(uuid, uuid, text[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.user_has_role_in_tenant(uuid, uuid, text[]) TO authenticated, service_role;

ALTER FUNCTION public.was_hired_by(uuid, uuid, uuid) SET SCHEMA private;
ALTER FUNCTION private.was_hired_by(uuid, uuid, uuid)
  SET search_path = pg_catalog, public, pg_temp;
REVOKE ALL ON FUNCTION private.was_hired_by(uuid, uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.was_hired_by(uuid, uuid, uuid) TO authenticated, service_role;

-- Public helper RPCs must never answer questions about another user's
-- permissions or super-owner status.
CREATE OR REPLACE FUNCTION public.is_super_owner(_user_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
  SELECT CASE
    WHEN auth.uid() IS NULL OR _user_id IS DISTINCT FROM auth.uid() THEN false
    ELSE EXISTS (SELECT 1 FROM public.super_owners WHERE user_id = auth.uid())
  END;
$$;

CREATE OR REPLACE FUNCTION public.has_permission(
  _user_id uuid,
  _tenant_id uuid,
  _permission_key text
)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
  v_override boolean;
BEGIN
  IF auth.uid() IS NULL OR _user_id IS DISTINCT FROM auth.uid()
     OR _tenant_id IS NULL OR NULLIF(btrim(_permission_key), '') IS NULL THEN
    RETURN false;
  END IF;

  IF public.is_super_owner(auth.uid()) THEN
    RETURN true;
  END IF;

  SELECT granted INTO v_override
  FROM public.user_permission_overrides
  WHERE user_id = auth.uid()
    AND tenant_id = _tenant_id
    AND permission_key = _permission_key
  LIMIT 1;

  IF v_override IS NOT NULL THEN
    RETURN v_override;
  END IF;

  RETURN EXISTS (
    SELECT 1
    FROM public.user_roles ur
    JOIN public.role_permissions rp
      ON rp.builtin_role = ur.role
     AND rp.role_kind = 'builtin'
     AND (rp.tenant_id = _tenant_id OR rp.tenant_id IS NULL)
    WHERE ur.user_id = auth.uid()
      AND ur.tenant_id = _tenant_id
      AND rp.permission_key = _permission_key
  );
END;
$$;

REVOKE ALL ON FUNCTION public.is_super_owner(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_super_owner(uuid) TO authenticated, service_role;
REVOKE ALL ON FUNCTION public.has_permission(uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.has_permission(uuid, uuid, text) TO authenticated, service_role;

-- Atomic stock changes reject negative balances and enforce tenant ownership
-- of both product and branch. The conditional upsert closes the oversell race.
CREATE OR REPLACE FUNCTION public.apply_stock_change(
  _tenant_id uuid,
  _product_id uuid,
  _branch_id uuid,
  _delta numeric
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
  v_rows integer;
BEGIN
  IF _tenant_id IS NULL OR _product_id IS NULL OR _branch_id IS NULL
     OR _delta IS NULL OR _delta = 'NaN'::numeric
     OR abs(_delta) > 999999999 THEN
    RAISE EXCEPTION 'Invalid stock change request' USING ERRCODE = '22023';
  END IF;

  PERFORM 1
    FROM public.products
   WHERE id = _product_id AND tenant_id = _tenant_id
   FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Product does not belong to the requested tenant'
      USING ERRCODE = '23503';
  END IF;

  PERFORM 1
    FROM public.branches
   WHERE id = _branch_id AND tenant_id = _tenant_id
   FOR KEY SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Branch does not belong to the requested tenant'
      USING ERRCODE = '23503';
  END IF;

  INSERT INTO public.inventory (tenant_id, product_id, branch_id, quantity, updated_at)
  VALUES (_tenant_id, _product_id, _branch_id, _delta, now())
  ON CONFLICT (product_id, branch_id) DO UPDATE
    SET quantity = public.inventory.quantity + EXCLUDED.quantity,
        updated_at = now()
    WHERE public.inventory.tenant_id = EXCLUDED.tenant_id
      AND public.inventory.quantity + EXCLUDED.quantity >= 0;

  GET DIAGNOSTICS v_rows = ROW_COUNT;
  IF v_rows = 0 THEN
    RAISE EXCEPTION 'Insufficient stock or inventory tenant mismatch'
      USING ERRCODE = '23514';
  END IF;
END;
$$;
REVOKE ALL ON FUNCTION public.apply_stock_change(uuid, uuid, uuid, numeric) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.apply_stock_change(uuid, uuid, uuid, numeric) TO service_role;

-- Purchase receiving now validates the branch explicitly. A warehouse role
-- must be assigned to the selected branch; a NULL branch is not global access.
CREATE OR REPLACE FUNCTION public.create_purchase_with_items(
  _tenant_id uuid,
  _branch_id uuid,
  _user_id uuid,
  _supplier_id uuid,
  _reference text,
  _notes text,
  _items jsonb
)
RETURNS public.purchases
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
  v_item jsonb;
  v_product_id uuid;
  v_quantity numeric(14,3);
  v_cost_price numeric(12,2);
  v_total numeric(12,2) := 0;
  v_purchase public.purchases%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL OR auth.uid() <> _user_id THEN
    RAISE EXCEPTION 'Authenticated purchaser identity mismatch'
      USING ERRCODE = '42501';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.branches
    WHERE id = _branch_id AND tenant_id = _tenant_id AND is_active = true
  ) THEN
    RAISE EXCEPTION 'Branch does not belong to the requested tenant or is inactive'
      USING ERRCODE = '23503';
  END IF;

  IF NOT (
    private.is_tenant_admin(auth.uid(), _tenant_id)
    OR EXISTS (
      SELECT 1 FROM public.user_roles
      WHERE user_id = auth.uid()
        AND tenant_id = _tenant_id
        AND role = 'warehouse'
        AND branch_id = _branch_id
    )
  ) THEN
    RAISE EXCEPTION 'You cannot receive purchases in this branch'
      USING ERRCODE = '42501';
  END IF;

  IF _supplier_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.suppliers
    WHERE id = _supplier_id AND tenant_id = _tenant_id
  ) THEN
    RAISE EXCEPTION 'Supplier does not belong to the requested tenant'
      USING ERRCODE = '23503';
  END IF;

  IF _items IS NULL OR jsonb_typeof(_items) <> 'array'
     OR jsonb_array_length(_items) = 0
     OR jsonb_array_length(_items) > 300 THEN
    RAISE EXCEPTION 'Purchase must contain between 1 and 300 items'
      USING ERRCODE = '22023';
  END IF;

  FOR v_item IN
    SELECT value FROM jsonb_array_elements(_items)
    ORDER BY (value->>'product_id')::uuid
  LOOP
    v_product_id := (v_item->>'product_id')::uuid;
    v_quantity := (v_item->>'quantity')::numeric;
    v_cost_price := (v_item->>'cost_price')::numeric;

    IF v_product_id IS NULL OR v_quantity IS NULL OR v_quantity <= 0
       OR v_quantity > 999999.999 OR v_cost_price IS NULL
       OR v_cost_price < 0 OR v_cost_price = 'NaN'::numeric THEN
      RAISE EXCEPTION 'Invalid purchase quantity or cost price'
        USING ERRCODE = '22023';
    END IF;

    PERFORM 1 FROM public.products
    WHERE id = v_product_id AND tenant_id = _tenant_id AND is_active = true
    FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Purchase product is unavailable or belongs to another tenant'
        USING ERRCODE = '23503';
    END IF;

    v_total := v_total + round(v_quantity * v_cost_price, 2);
  END LOOP;

  INSERT INTO public.purchases (
    tenant_id, branch_id, supplier_id, user_id,
    reference, notes, total, status
  )
  VALUES (
    _tenant_id, _branch_id, _supplier_id, _user_id,
    NULLIF(btrim(_reference), ''), NULLIF(btrim(_notes), ''),
    round(v_total, 2), 'received'
  )
  RETURNING * INTO v_purchase;

  FOR v_item IN
    SELECT value FROM jsonb_array_elements(_items)
    ORDER BY (value->>'product_id')::uuid
  LOOP
    v_product_id := (v_item->>'product_id')::uuid;
    v_quantity := (v_item->>'quantity')::numeric;
    v_cost_price := (v_item->>'cost_price')::numeric;

    INSERT INTO public.purchase_items (
      tenant_id, purchase_id, product_id, quantity, cost_price, line_total
    )
    VALUES (
      _tenant_id, v_purchase.id, v_product_id, v_quantity, v_cost_price,
      round(v_quantity * v_cost_price, 2)
    );
  END LOOP;

  RETURN v_purchase;
END;
$$;

REVOKE ALL ON FUNCTION public.create_purchase_with_items(uuid, uuid, uuid, uuid, text, text, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_purchase_with_items(uuid, uuid, uuid, uuid, text, text, jsonb) TO authenticated, service_role;

-- Serialize checkout with cash-session closure. A checkout cannot commit
-- against a session being closed concurrently.
CREATE OR REPLACE FUNCTION public.create_sale_with_items(
  _tenant_id uuid,
  _branch_id uuid,
  _cashier_id uuid,
  _session_id uuid,
  _discount numeric,
  _payment_method public.payment_method,
  _items jsonb
)
RETURNS public.sales
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
  v_tax_rate numeric(5,2);
  v_subtotal numeric(12,2) := 0;
  v_discount numeric(12,2);
  v_taxable numeric(12,2);
  v_tax_amount numeric(12,2);
  v_total numeric(12,2);
  v_item jsonb;
  v_product public.products%ROWTYPE;
  v_product_id uuid;
  v_quantity numeric(12,3);
  v_sale public.sales%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL OR auth.uid() <> _cashier_id THEN
    RAISE EXCEPTION 'Authenticated cashier identity mismatch'
      USING ERRCODE = '42501';
  END IF;

  IF NOT private.can_access_branch(auth.uid(), _tenant_id, _branch_id) THEN
    RAISE EXCEPTION 'You cannot create sales in this branch'
      USING ERRCODE = '42501';
  END IF;

  PERFORM 1
    FROM public.cash_sessions cs
   WHERE cs.id = _session_id
     AND cs.tenant_id = _tenant_id
     AND cs.branch_id = _branch_id
     AND cs.cashier_id = _cashier_id
     AND cs.status = 'open'
   FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'An open cashier session for this branch is required'
      USING ERRCODE = '55000';
  END IF;

  IF _items IS NULL OR jsonb_typeof(_items) <> 'array'
     OR jsonb_array_length(_items) = 0
     OR jsonb_array_length(_items) > 300 THEN
    RAISE EXCEPTION 'Sale must contain between 1 and 300 items'
      USING ERRCODE = '22023';
  END IF;

  IF _payment_method IS NULL THEN
    RAISE EXCEPTION 'Payment method is required' USING ERRCODE = '22023';
  END IF;

  SELECT tax_rate INTO v_tax_rate
  FROM public.tenants WHERE id = _tenant_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Tenant not found' USING ERRCODE = 'P0002';
  END IF;

  FOR v_item IN
    SELECT value FROM jsonb_array_elements(_items)
    ORDER BY (value->>'product_id')::uuid
  LOOP
    v_product_id := (v_item->>'product_id')::uuid;
    v_quantity := (v_item->>'quantity')::numeric;
    IF v_product_id IS NULL OR v_quantity IS NULL OR v_quantity <= 0
       OR v_quantity > 999999.999 THEN
      RAISE EXCEPTION 'Invalid item quantity or product'
        USING ERRCODE = '22023';
    END IF;

    SELECT * INTO v_product
    FROM public.products
    WHERE id = v_product_id AND tenant_id = _tenant_id AND is_active = true
    FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Product is unavailable or belongs to another tenant'
        USING ERRCODE = '23503';
    END IF;
    IF v_product.cost_price < 0 OR v_product.sale_price < 0
       OR v_product.cost_price = 'NaN'::numeric
       OR v_product.sale_price = 'NaN'::numeric THEN
      RAISE EXCEPTION 'Product prices cannot be negative or invalid'
        USING ERRCODE = '22023';
    END IF;
    v_subtotal := v_subtotal + round(v_product.sale_price * v_quantity, 2);
  END LOOP;

  v_discount := COALESCE(_discount, 0);
  IF v_discount < 0 OR v_discount > v_subtotal OR v_discount = 'NaN'::numeric THEN
    RAISE EXCEPTION 'Discount must be between zero and the subtotal'
      USING ERRCODE = '22023';
  END IF;

  v_taxable := greatest(v_subtotal - v_discount, 0);
  v_tax_amount := round(v_taxable * (v_tax_rate / 100), 2);
  v_total := round(v_taxable + v_tax_amount, 2);

  INSERT INTO public.sales (
    tenant_id, branch_id, cashier_id, session_id, invoice_no,
    subtotal, discount, tax_amount, total, payment_method
  )
  VALUES (
    _tenant_id, _branch_id, _cashier_id, _session_id, 0,
    v_subtotal, v_discount, v_tax_amount, v_total, _payment_method
  )
  RETURNING * INTO v_sale;

  FOR v_item IN
    SELECT value FROM jsonb_array_elements(_items)
    ORDER BY (value->>'product_id')::uuid
  LOOP
    v_product_id := (v_item->>'product_id')::uuid;
    v_quantity := (v_item->>'quantity')::numeric;
    SELECT * INTO v_product
    FROM public.products
    WHERE id = v_product_id AND tenant_id = _tenant_id AND is_active = true
    FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Product became unavailable during checkout'
        USING ERRCODE = '23503';
    END IF;

    INSERT INTO public.sale_items (
      tenant_id, sale_id, product_id, product_name,
      quantity, unit_price, tax_rate, line_total, cost_price_snapshot
    )
    VALUES (
      _tenant_id, v_sale.id, v_product.id, v_product.name,
      v_quantity, v_product.sale_price, v_tax_rate,
      round(v_product.sale_price * v_quantity, 2), v_product.cost_price
    );
  END LOOP;

  INSERT INTO public.payments(tenant_id, sale_id, method, amount)
  VALUES (_tenant_id, v_sale.id, _payment_method, v_total);

  RETURN v_sale;
END;
$$;

REVOKE ALL ON FUNCTION public.create_sale_with_items(uuid, uuid, uuid, uuid, numeric, public.payment_method, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_sale_with_items(uuid, uuid, uuid, uuid, numeric, public.payment_method, jsonb) TO authenticated, service_role;

COMMIT;


-- =====================================================================

-- SOURCE MIGRATION: 20261111000016_auditable_returns_and_refunds.sql
-- =====================================================================

-- Auditable sale refunds and supplier returns. Never delete financial source rows.
BEGIN;

CREATE TABLE public.sale_refunds (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id uuid NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  sale_id uuid NOT NULL REFERENCES public.sales(id) ON DELETE RESTRICT,
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  cash_session_id uuid NULL REFERENCES public.cash_sessions(id) ON DELETE SET NULL,
  processed_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  refund_method public.payment_method NOT NULL,
  subtotal numeric(12,2) NOT NULL DEFAULT 0 CHECK (subtotal >= 0),
  discount numeric(12,2) NOT NULL DEFAULT 0 CHECK (discount >= 0),
  tax_amount numeric(12,2) NOT NULL DEFAULT 0 CHECK (tax_amount >= 0),
  total numeric(12,2) NOT NULL DEFAULT 0 CHECK (total >= 0),
  reason text NOT NULL CHECK (length(btrim(reason)) BETWEEN 2 AND 500),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.sale_refund_items (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id uuid NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  refund_id uuid NOT NULL REFERENCES public.sale_refunds(id) ON DELETE RESTRICT,
  sale_item_id uuid NOT NULL REFERENCES public.sale_items(id) ON DELETE RESTRICT,
  product_id uuid NULL REFERENCES public.products(id) ON DELETE SET NULL,
  product_name text NOT NULL,
  quantity numeric(14,3) NOT NULL CHECK (quantity > 0),
  unit_price numeric(12,2) NOT NULL CHECK (unit_price >= 0),
  cost_price_snapshot numeric(12,2) NULL,
  subtotal_amount numeric(12,2) NOT NULL CHECK (subtotal_amount >= 0),
  discount_amount numeric(12,2) NOT NULL CHECK (discount_amount >= 0),
  tax_amount numeric(12,2) NOT NULL CHECK (tax_amount >= 0),
  total_amount numeric(12,2) NOT NULL CHECK (total_amount >= 0),
  restocked boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.purchase_returns (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id uuid NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  purchase_id uuid NOT NULL REFERENCES public.purchases(id) ON DELETE RESTRICT,
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  processed_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  total numeric(12,2) NOT NULL DEFAULT 0 CHECK (total >= 0),
  reason text NOT NULL CHECK (length(btrim(reason)) BETWEEN 2 AND 500),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.purchase_return_items (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id uuid NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  purchase_return_id uuid NOT NULL REFERENCES public.purchase_returns(id) ON DELETE RESTRICT,
  purchase_item_id uuid NOT NULL REFERENCES public.purchase_items(id) ON DELETE RESTRICT,
  product_id uuid NOT NULL REFERENCES public.products(id) ON DELETE RESTRICT,
  product_name text NOT NULL,
  quantity numeric(14,3) NOT NULL CHECK (quantity > 0),
  cost_price numeric(12,2) NOT NULL CHECK (cost_price >= 0),
  line_total numeric(12,2) NOT NULL CHECK (line_total >= 0),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX idx_sale_refunds_tenant_created ON public.sale_refunds(tenant_id, created_at DESC);
CREATE INDEX idx_sale_refunds_sale ON public.sale_refunds(sale_id, created_at DESC);
CREATE INDEX idx_sale_refunds_cash_session ON public.sale_refunds(cash_session_id) WHERE cash_session_id IS NOT NULL;
CREATE INDEX idx_sale_refund_items_refund ON public.sale_refund_items(refund_id);
CREATE INDEX idx_sale_refund_items_sale_item ON public.sale_refund_items(sale_item_id);
CREATE INDEX idx_purchase_returns_tenant_created ON public.purchase_returns(tenant_id, created_at DESC);
CREATE INDEX idx_purchase_returns_purchase ON public.purchase_returns(purchase_id, created_at DESC);
CREATE INDEX idx_purchase_return_items_return ON public.purchase_return_items(purchase_return_id);
CREATE INDEX idx_purchase_return_items_purchase_item ON public.purchase_return_items(purchase_item_id);

ALTER TABLE public.sale_refunds ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sale_refund_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.purchase_returns ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.purchase_return_items ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Members view refunds in accessible branches"
ON public.sale_refunds FOR SELECT TO authenticated
USING (private.can_access_branch(auth.uid(), tenant_id, branch_id));

CREATE POLICY "Members view refund items via refund"
ON public.sale_refund_items FOR SELECT TO authenticated
USING (EXISTS (
  SELECT 1 FROM public.sale_refunds r
  WHERE r.id = refund_id AND r.tenant_id = sale_refund_items.tenant_id
    AND private.can_access_branch(auth.uid(), r.tenant_id, r.branch_id)
));

CREATE POLICY "Members view supplier returns in accessible branches"
ON public.purchase_returns FOR SELECT TO authenticated
USING (private.can_access_branch(auth.uid(), tenant_id, branch_id));

CREATE POLICY "Members view supplier return items via return"
ON public.purchase_return_items FOR SELECT TO authenticated
USING (EXISTS (
  SELECT 1 FROM public.purchase_returns r
  WHERE r.id = purchase_return_id AND r.tenant_id = purchase_return_items.tenant_id
    AND private.can_access_branch(auth.uid(), r.tenant_id, r.branch_id)
));

GRANT SELECT ON public.sale_refunds, public.sale_refund_items,
  public.purchase_returns, public.purchase_return_items TO authenticated, service_role;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON public.sale_refunds, public.sale_refund_items,
  public.purchase_returns, public.purchase_return_items FROM anon, authenticated;

CREATE OR REPLACE FUNCTION public.create_sale_refund(
  _tenant_id uuid,
  _sale_id uuid,
  _reason text,
  _refund_method public.payment_method,
  _items jsonb
)
RETURNS public.sale_refunds
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
  v_sale public.sales%ROWTYPE;
  v_line public.sale_items%ROWTYPE;
  v_item jsonb;
  v_refund public.sale_refunds%ROWTYPE;
  v_sale_item_id uuid;
  v_qty numeric(14,3);
  v_prior_qty numeric(14,3);
  v_prior_subtotal numeric(12,2);
  v_prior_discount numeric(12,2);
  v_prior_tax numeric(12,2);
  v_target_discount numeric(12,2);
  v_target_tax numeric(12,2);
  v_line_subtotal numeric(12,2);
  v_line_discount numeric(12,2);
  v_line_tax numeric(12,2);
  v_line_total numeric(12,2);
  v_restock boolean;
  v_session_id uuid;
  v_is_full boolean := true;
  v_last_item_id uuid;
  v_prior_sale_subtotal numeric(12,2);
  v_prior_sale_discount numeric(12,2);
  v_prior_sale_tax numeric(12,2);
  v_sum_subtotal numeric(12,2);
  v_sum_discount numeric(12,2);
  v_sum_tax numeric(12,2);
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501'; END IF;
  IF _tenant_id IS NULL OR _sale_id IS NULL OR _reason IS NULL OR length(btrim(_reason)) NOT BETWEEN 2 AND 500
     OR _refund_method IS NULL OR _refund_method NOT IN ('cash','card','transfer') THEN
    RAISE EXCEPTION 'Invalid refund details or payment method' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_sale FROM public.sales
  WHERE id = _sale_id AND tenant_id = _tenant_id
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Sale not found in this tenant' USING ERRCODE = 'P0002'; END IF;
  IF v_sale.status <> 'completed' THEN RAISE EXCEPTION 'Only completed sales can be refunded' USING ERRCODE = '55000'; END IF;
  IF NOT private.is_tenant_admin(auth.uid(), _tenant_id) THEN
    RAISE EXCEPTION 'Only tenant owners or managers can approve sale refunds' USING ERRCODE = '42501';
  END IF;
  IF _items IS NULL OR jsonb_typeof(_items) <> 'array'
     OR jsonb_array_length(_items) = 0 OR jsonb_array_length(_items) > 300 THEN
    RAISE EXCEPTION 'Refund must contain between 1 and 300 items' USING ERRCODE = '22023';
  END IF;
  IF (SELECT count(*) FROM jsonb_array_elements(_items))
     <> (SELECT count(DISTINCT value->>'sale_item_id') FROM jsonb_array_elements(_items)) THEN
    RAISE EXCEPTION 'A sale item may appear only once in a refund request' USING ERRCODE = '22023';
  END IF;

  IF _refund_method = 'cash' THEN
    SELECT id INTO v_session_id FROM public.cash_sessions
    WHERE tenant_id = _tenant_id AND branch_id = v_sale.branch_id
      AND cashier_id = auth.uid() AND status = 'open'
    ORDER BY opened_at DESC LIMIT 1 FOR UPDATE;
    IF v_session_id IS NULL THEN
      RAISE EXCEPTION 'Open a cash session in this branch before issuing a cash refund' USING ERRCODE = '55000';
    END IF;
  END IF;

  FOR v_item IN
    SELECT value FROM jsonb_array_elements(_items)
    ORDER BY (value->>'sale_item_id')::uuid
  LOOP
    v_sale_item_id := (v_item->>'sale_item_id')::uuid;
    v_qty := (v_item->>'quantity')::numeric;
    v_restock := COALESCE((v_item->>'restock')::boolean, true);
    IF v_sale_item_id IS NULL OR v_qty IS NULL OR v_qty <= 0 OR v_qty > 999999.999 THEN
      RAISE EXCEPTION 'Invalid refund item or quantity' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO v_line FROM public.sale_items
    WHERE id = v_sale_item_id AND sale_id = _sale_id AND tenant_id = _tenant_id
    FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Refund item does not belong to this sale' USING ERRCODE = '23503'; END IF;
    IF v_restock AND v_line.product_id IS NULL THEN
      RAISE EXCEPTION 'A deleted product cannot be restocked; mark this returned item as not restocked' USING ERRCODE = '22023';
    END IF;
    SELECT COALESCE(sum(ri.quantity),0), COALESCE(sum(ri.subtotal_amount),0),
           COALESCE(sum(ri.discount_amount),0), COALESCE(sum(ri.tax_amount),0)
      INTO v_prior_qty, v_prior_subtotal, v_prior_discount, v_prior_tax
    FROM public.sale_refund_items ri
    JOIN public.sale_refunds r ON r.id = ri.refund_id
    WHERE ri.sale_item_id = v_sale_item_id AND r.sale_id = _sale_id;
    IF v_prior_qty + v_qty > v_line.quantity THEN
      RAISE EXCEPTION 'Refund quantity exceeds the remaining quantity for product %', v_line.product_name
        USING ERRCODE = '23514';
    END IF;
  END LOOP;

  SELECT COALESCE(sum(subtotal),0), COALESCE(sum(discount),0), COALESCE(sum(tax_amount),0)
    INTO v_prior_sale_subtotal, v_prior_sale_discount, v_prior_sale_tax
  FROM public.sale_refunds WHERE sale_id = _sale_id;

  IF EXISTS (
    SELECT 1 FROM public.sale_items si
    WHERE si.sale_id = _sale_id
      AND COALESCE((SELECT sum(ri.quantity) FROM public.sale_refund_items ri
        JOIN public.sale_refunds r ON r.id=ri.refund_id WHERE ri.sale_item_id=si.id AND r.sale_id=_sale_id),0)
      + COALESCE((SELECT sum((req.value->>'quantity')::numeric) FROM jsonb_array_elements(_items) AS req(value)
        WHERE req.value->>'sale_item_id'=si.id::text),0) < si.quantity
  ) THEN v_is_full := false; END IF;

  INSERT INTO public.sale_refunds (
    tenant_id, sale_id, branch_id, cash_session_id, processed_by,
    refund_method, subtotal, discount, tax_amount, total, reason
  ) VALUES (
    _tenant_id, _sale_id, v_sale.branch_id, v_session_id, auth.uid(),
    _refund_method, 0, 0, 0, 0, btrim(_reason)
  ) RETURNING * INTO v_refund;

  FOR v_item IN
    SELECT value FROM jsonb_array_elements(_items)
    ORDER BY (value->>'sale_item_id')::uuid
  LOOP
    v_sale_item_id := (v_item->>'sale_item_id')::uuid;
    v_qty := (v_item->>'quantity')::numeric;
    v_restock := COALESCE((v_item->>'restock')::boolean, true);
    SELECT * INTO v_line FROM public.sale_items
    WHERE id = v_sale_item_id AND sale_id = _sale_id AND tenant_id = _tenant_id;

    SELECT COALESCE(sum(ri.quantity),0), COALESCE(sum(ri.subtotal_amount),0),
           COALESCE(sum(ri.discount_amount),0), COALESCE(sum(ri.tax_amount),0)
      INTO v_prior_qty, v_prior_subtotal, v_prior_discount, v_prior_tax
    FROM public.sale_refund_items ri
    JOIN public.sale_refunds r ON r.id = ri.refund_id
    WHERE ri.sale_item_id = v_sale_item_id AND r.sale_id = _sale_id;

    v_target_discount := CASE WHEN v_sale.subtotal = 0 THEN 0
      ELSE round(v_sale.discount * (v_line.line_total / v_sale.subtotal), 2) END;
    v_target_tax := CASE WHEN (v_sale.subtotal - v_sale.discount) = 0 THEN 0
      ELSE round(v_sale.tax_amount * ((v_line.line_total - v_target_discount) /
        (v_sale.subtotal - v_sale.discount)), 2) END;

    IF v_prior_qty + v_qty = v_line.quantity THEN
      v_line_subtotal := v_line.line_total - v_prior_subtotal;
      v_line_discount := v_target_discount - v_prior_discount;
      v_line_tax := v_target_tax - v_prior_tax;
    ELSE
      v_line_subtotal := round(v_line.line_total * v_qty / v_line.quantity, 2);
      v_line_discount := round(v_target_discount * v_qty / v_line.quantity, 2);
      v_line_tax := round(v_target_tax * v_qty / v_line.quantity, 2);
    END IF;
    v_line_total := greatest(v_line_subtotal - v_line_discount + v_line_tax, 0);

    INSERT INTO public.sale_refund_items (
      tenant_id, refund_id, sale_item_id, product_id, product_name,
      quantity, unit_price, cost_price_snapshot, subtotal_amount,
      discount_amount, tax_amount, total_amount, restocked
    ) VALUES (
      _tenant_id, v_refund.id, v_line.id, v_line.product_id, v_line.product_name,
      v_qty, v_line.unit_price, v_line.cost_price_snapshot, v_line_subtotal,
      v_line_discount, v_line_tax, v_line_total, v_restock
    ) RETURNING id INTO v_last_item_id;

    IF v_restock THEN
      PERFORM public.apply_stock_change(_tenant_id, v_line.product_id, v_sale.branch_id, v_qty);
      INSERT INTO public.inventory_transactions (
        tenant_id, product_id, branch_id, user_id, txn_type, quantity,
        reference_type, reference_id, reason
      ) VALUES (
        _tenant_id, v_line.product_id, v_sale.branch_id, auth.uid(), 'refund', v_qty,
        'sale_refund', v_refund.id, 'إرجاع صنف من فاتورة بيع'
      );
    END IF;
  END LOOP;

  IF v_is_full AND v_last_item_id IS NOT NULL THEN
    SELECT COALESCE(sum(subtotal_amount),0), COALESCE(sum(discount_amount),0), COALESCE(sum(tax_amount),0)
      INTO v_sum_subtotal, v_sum_discount, v_sum_tax
    FROM public.sale_refund_items WHERE refund_id = v_refund.id;
    UPDATE public.sale_refund_items
       SET subtotal_amount = subtotal_amount + ((v_sale.subtotal - v_prior_sale_subtotal) - v_sum_subtotal),
           discount_amount = discount_amount + ((v_sale.discount - v_prior_sale_discount) - v_sum_discount),
           tax_amount = tax_amount + ((v_sale.tax_amount - v_prior_sale_tax) - v_sum_tax),
           total_amount = total_amount
             + ((v_sale.subtotal - v_prior_sale_subtotal) - v_sum_subtotal)
             - ((v_sale.discount - v_prior_sale_discount) - v_sum_discount)
             + ((v_sale.tax_amount - v_prior_sale_tax) - v_sum_tax)
     WHERE id = v_last_item_id;
  END IF;

  UPDATE public.sale_refunds r
     SET subtotal = x.subtotal, discount = x.discount, tax_amount = x.tax_amount,
         total = x.subtotal - x.discount + x.tax_amount
    FROM (
      SELECT COALESCE(sum(subtotal_amount),0) subtotal,
             COALESCE(sum(discount_amount),0) discount,
             COALESCE(sum(tax_amount),0) tax_amount
      FROM public.sale_refund_items WHERE refund_id = v_refund.id
    ) x
   WHERE r.id = v_refund.id
  RETURNING * INTO v_refund;

  IF v_refund.total <= 0 THEN RAISE EXCEPTION 'Refund total must be greater than zero' USING ERRCODE = '22023'; END IF;

  IF v_is_full THEN
    UPDATE public.sales SET status = 'refunded', updated_at = now()
    WHERE id = _sale_id AND tenant_id = _tenant_id;
  END IF;

  RETURN v_refund;
END;
$$;

CREATE OR REPLACE FUNCTION public.create_purchase_return(
  _tenant_id uuid,
  _purchase_id uuid,
  _reason text,
  _items jsonb
)
RETURNS public.purchase_returns
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
  v_purchase public.purchases%ROWTYPE;
  v_line public.purchase_items%ROWTYPE;
  v_item jsonb;
  v_return public.purchase_returns%ROWTYPE;
  v_item_id uuid;
  v_qty numeric(14,3);
  v_prior_qty numeric(14,3);
  v_total numeric(12,2) := 0;
  v_line_total numeric(12,2);
  v_last_product_id uuid;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501'; END IF;
  IF _tenant_id IS NULL OR _purchase_id IS NULL OR _reason IS NULL OR length(btrim(_reason)) NOT BETWEEN 2 AND 500 THEN
    RAISE EXCEPTION 'Invalid supplier return details' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO v_purchase FROM public.purchases WHERE id = _purchase_id AND tenant_id = _tenant_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Purchase not found in this tenant' USING ERRCODE = 'P0002'; END IF;
  IF v_purchase.status <> 'received' THEN RAISE EXCEPTION 'Only received purchases can be returned' USING ERRCODE = '55000'; END IF;
  IF NOT (
    private.is_tenant_admin(auth.uid(), _tenant_id)
    OR EXISTS (SELECT 1 FROM public.user_roles
      WHERE user_id = auth.uid() AND tenant_id = _tenant_id
        AND role = 'warehouse' AND branch_id = v_purchase.branch_id)
  ) THEN RAISE EXCEPTION 'You cannot return purchases from this branch' USING ERRCODE = '42501'; END IF;
  IF _items IS NULL OR jsonb_typeof(_items) <> 'array' OR jsonb_array_length(_items) = 0 OR jsonb_array_length(_items) > 300 THEN
    RAISE EXCEPTION 'Return must contain between 1 and 300 items' USING ERRCODE = '22023';
  END IF;
  IF (SELECT count(*) FROM jsonb_array_elements(_items))
     <> (SELECT count(DISTINCT value->>'purchase_item_id') FROM jsonb_array_elements(_items)) THEN
    RAISE EXCEPTION 'A purchase item may appear only once in a return request' USING ERRCODE = '22023';
  END IF;

  FOR v_item IN SELECT value FROM jsonb_array_elements(_items) ORDER BY (value->>'purchase_item_id')::uuid LOOP
    v_item_id := (v_item->>'purchase_item_id')::uuid;
    v_qty := (v_item->>'quantity')::numeric;
    IF v_item_id IS NULL OR v_qty IS NULL OR v_qty <= 0 OR v_qty > 999999.999 THEN
      RAISE EXCEPTION 'Invalid purchase return item or quantity' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO v_line FROM public.purchase_items
    WHERE id = v_item_id AND purchase_id = _purchase_id AND tenant_id = _tenant_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Return item does not belong to this purchase' USING ERRCODE = '23503'; END IF;
    SELECT COALESCE(sum(ri.quantity),0) INTO v_prior_qty
    FROM public.purchase_return_items ri
    JOIN public.purchase_returns r ON r.id = ri.purchase_return_id
    WHERE ri.purchase_item_id = v_item_id AND r.purchase_id = _purchase_id;
    IF v_prior_qty + v_qty > v_line.quantity THEN
      RAISE EXCEPTION 'Return quantity exceeds the remaining purchased quantity for %', v_line.id USING ERRCODE = '23514';
    END IF;
    v_total := v_total + round(v_line.cost_price * v_qty, 2);
  END LOOP;

  INSERT INTO public.purchase_returns (tenant_id, purchase_id, branch_id, processed_by, total, reason)
  VALUES (_tenant_id, _purchase_id, v_purchase.branch_id, auth.uid(), round(v_total,2), btrim(_reason))
  RETURNING * INTO v_return;

  FOR v_item IN SELECT value FROM jsonb_array_elements(_items) ORDER BY (value->>'purchase_item_id')::uuid LOOP
    v_item_id := (v_item->>'purchase_item_id')::uuid;
    v_qty := (v_item->>'quantity')::numeric;
    SELECT * INTO v_line FROM public.purchase_items WHERE id = v_item_id AND purchase_id = _purchase_id AND tenant_id = _tenant_id;
    v_line_total := round(v_line.cost_price * v_qty, 2);

    INSERT INTO public.purchase_return_items (
      tenant_id, purchase_return_id, purchase_item_id, product_id,
      product_name, quantity, cost_price, line_total
    ) VALUES (
      _tenant_id, v_return.id, v_line.id, v_line.product_id,
      COALESCE((SELECT p.name FROM public.products p WHERE p.id=v_line.product_id), 'منتج محذوف'),
      v_qty, v_line.cost_price, v_line_total
    );

    PERFORM public.apply_stock_change(_tenant_id, v_line.product_id, v_purchase.branch_id, -v_qty);
    INSERT INTO public.inventory_transactions (
      tenant_id, product_id, branch_id, user_id, txn_type, quantity,
      reference_type, reference_id, reason
    ) VALUES (
      _tenant_id, v_line.product_id, v_purchase.branch_id, auth.uid(), 'out', -v_qty,
      'purchase_return', v_return.id, 'إرجاع بضاعة إلى المورد'
    );
  END LOOP;
  RETURN v_return;
END;
$$;

REVOKE ALL ON FUNCTION public.create_sale_refund(uuid, uuid, text, public.payment_method, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_sale_refund(uuid, uuid, text, public.payment_method, jsonb) TO authenticated, service_role;
REVOKE ALL ON FUNCTION public.create_purchase_return(uuid, uuid, text, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_purchase_return(uuid, uuid, text, jsonb) TO authenticated, service_role;

-- Cash closing is net of cash refunds issued from that same open session.
CREATE OR REPLACE FUNCTION public.close_cash_session(_session_id uuid, _closing_balance numeric)
RETURNS public.cash_sessions
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
  v_session public.cash_sessions%ROWTYPE;
  v_expected numeric(12,2);
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501'; END IF;
  IF _closing_balance IS NULL OR _closing_balance < 0 OR _closing_balance = 'NaN'::numeric THEN
    RAISE EXCEPTION 'Closing balance must be zero or greater' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO v_session FROM public.cash_sessions WHERE id = _session_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Cash session not found' USING ERRCODE = 'P0002'; END IF;
  IF v_session.status <> 'open' THEN RAISE EXCEPTION 'Cash session is already closed' USING ERRCODE = '55000'; END IF;
  IF auth.uid() <> v_session.cashier_id AND NOT private.is_tenant_admin(auth.uid(), v_session.tenant_id) THEN
    RAISE EXCEPTION 'You cannot close this cashier session' USING ERRCODE = '42501';
  END IF;
  SELECT round(v_session.opening_balance
      + COALESCE((SELECT sum(p.amount) FROM public.payments p
        JOIN public.sales s ON s.id=p.sale_id
        WHERE s.session_id=v_session.id AND s.tenant_id=v_session.tenant_id
          AND s.status IN ('completed','refunded') AND p.method='cash'),0)
      - COALESCE((SELECT sum(r.total) FROM public.sale_refunds r
        WHERE r.cash_session_id=v_session.id AND r.tenant_id=v_session.tenant_id
          AND r.refund_method='cash'),0), 2)
    INTO v_expected;
  UPDATE public.cash_sessions SET status='closed', closing_balance=_closing_balance,
    expected_cash=v_expected, cash_difference=round(_closing_balance-v_expected,2),
    closed_at=now(), updated_at=now()
  WHERE id=v_session.id RETURNING * INTO v_session;
  RETURN v_session;
END;
$$;
REVOKE ALL ON FUNCTION public.close_cash_session(uuid, numeric) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.close_cash_session(uuid, numeric) TO authenticated, service_role;

-- Profitability now reflects partial/full customer returns and the cost of
-- returned stock, without inventing costs for historical rows.
CREATE OR REPLACE VIEW public.sales_profitability
WITH (security_invoker = true)
AS
WITH refunded AS (
  SELECT ri.sale_item_id,
         sum(ri.quantity) FILTER (WHERE ri.restocked) AS restocked_quantity
  FROM public.sale_refund_items ri
  GROUP BY ri.sale_item_id
),
refund_totals AS (
  SELECT sale_id,
         sum(subtotal - discount) AS refunded_net_revenue
  FROM public.sale_refunds
  GROUP BY sale_id
),
item_costs AS (
  SELECT s.id AS sale_id,
         sum(COALESCE(si.quantity - COALESCE(r.restocked_quantity,0), si.quantity)
             * si.cost_price_snapshot) AS remaining_cogs,
         count(*) FILTER (
           WHERE si.cost_price_snapshot IS NULL
             AND si.quantity - COALESCE(r.restocked_quantity,0) > 0
         ) AS unknown_cost_items
  FROM public.sales s
  LEFT JOIN public.sale_items si ON si.sale_id=s.id AND si.tenant_id=s.tenant_id
  LEFT JOIN refunded r ON r.sale_item_id=si.id
  GROUP BY s.id
)
SELECT s.id AS sale_id, s.tenant_id, s.branch_id, s.invoice_no, s.created_at,
       s.status, s.subtotal, s.discount,
       (s.subtotal - s.discount - COALESCE(rt.refunded_net_revenue,0)) AS net_revenue_before_tax,
       CASE WHEN ic.unknown_cost_items > 0 THEN NULL ELSE COALESCE(ic.remaining_cogs,0) END AS cost_of_goods_sold,
       CASE WHEN ic.unknown_cost_items > 0 THEN NULL
            ELSE (s.subtotal - s.discount - COALESCE(rt.refunded_net_revenue,0)) - COALESCE(ic.remaining_cogs,0)
       END AS gross_profit,
       ic.unknown_cost_items AS items_with_unknown_cost
FROM public.sales s
LEFT JOIN refund_totals rt ON rt.sale_id=s.id
LEFT JOIN item_costs ic ON ic.sale_id=s.id
WHERE s.status IN ('completed','refunded');

COMMENT ON VIEW public.sales_profitability IS
  'Gross profitability after customer returns, before operating expenses and tax. Unknown remaining item costs yield NULL.';

COMMIT;



-- =====================================================================

-- SOURCE MIGRATION: 20261111000017_index_uncovered_foreign_keys.sql
-- =====================================================================

-- Cover all currently unindexed foreign-key columns.
-- Indexes are intentionally single-column-leading so FK checks and deletes
-- can find referencing rows efficiently, even when tenant-scoped composites exist.
BEGIN;
CREATE INDEX IF NOT EXISTS idx_attendance_tenant_id_fk ON public.attendance (tenant_id);
CREATE INDEX IF NOT EXISTS idx_bonuses_created_by_fk ON public.bonuses (created_by);
CREATE INDEX IF NOT EXISTS idx_bonuses_payroll_item_id_fk ON public.bonuses (payroll_item_id);
CREATE INDEX IF NOT EXISTS idx_bonuses_tenant_id_fk ON public.bonuses (tenant_id);
CREATE INDEX IF NOT EXISTS idx_branches_manager_id_fk ON public.branches (manager_id);
CREATE INDEX IF NOT EXISTS idx_cash_sessions_branch_id_fk ON public.cash_sessions (branch_id);
CREATE INDEX IF NOT EXISTS idx_companies_tenant_id_fk ON public.companies (tenant_id);
CREATE INDEX IF NOT EXISTS idx_custom_roles_copied_from_custom_fk ON public.custom_roles (copied_from_custom);
CREATE INDEX IF NOT EXISTS idx_deductions_created_by_fk ON public.deductions (created_by);
CREATE INDEX IF NOT EXISTS idx_deductions_payroll_item_id_fk ON public.deductions (payroll_item_id);
CREATE INDEX IF NOT EXISTS idx_deductions_tenant_id_fk ON public.deductions (tenant_id);
CREATE INDEX IF NOT EXISTS idx_departments_branch_id_fk ON public.departments (branch_id);
CREATE INDEX IF NOT EXISTS idx_departments_company_id_fk ON public.departments (company_id);
CREATE INDEX IF NOT EXISTS idx_departments_manager_id_fk ON public.departments (manager_id);
CREATE INDEX IF NOT EXISTS idx_departments_tenant_id_fk ON public.departments (tenant_id);
CREATE INDEX IF NOT EXISTS idx_employees_created_by_fk ON public.employees (created_by);
CREATE INDEX IF NOT EXISTS idx_expenses_branch_id_fk ON public.expenses (branch_id);
CREATE INDEX IF NOT EXISTS idx_expenses_category_id_fk ON public.expenses (category_id);
CREATE INDEX IF NOT EXISTS idx_expenses_user_id_fk ON public.expenses (user_id);
CREATE INDEX IF NOT EXISTS idx_inventory_transactions_user_id_fk ON public.inventory_transactions (user_id);
CREATE INDEX IF NOT EXISTS idx_leave_requests_approved_by_fk ON public.leave_requests (approved_by);
CREATE INDEX IF NOT EXISTS idx_leave_requests_created_by_fk ON public.leave_requests (created_by);
CREATE INDEX IF NOT EXISTS idx_leave_requests_leave_type_id_fk ON public.leave_requests (leave_type_id);
CREATE INDEX IF NOT EXISTS idx_leave_types_tenant_id_fk ON public.leave_types (tenant_id);
CREATE INDEX IF NOT EXISTS idx_payroll_items_employee_id_fk ON public.payroll_items (employee_id);
CREATE INDEX IF NOT EXISTS idx_payroll_items_tenant_id_fk ON public.payroll_items (tenant_id);
CREATE INDEX IF NOT EXISTS idx_payroll_runs_approved_by_fk ON public.payroll_runs (approved_by);
CREATE INDEX IF NOT EXISTS idx_payroll_runs_branch_id_fk ON public.payroll_runs (branch_id);
CREATE INDEX IF NOT EXISTS idx_payroll_runs_created_by_fk ON public.payroll_runs (created_by);
CREATE INDEX IF NOT EXISTS idx_profiles_tenant_id_fk ON public.profiles (tenant_id);
CREATE INDEX IF NOT EXISTS idx_purchase_items_product_id_fk ON public.purchase_items (product_id);
CREATE INDEX IF NOT EXISTS idx_purchase_return_items_product_id_fk ON public.purchase_return_items (product_id);
CREATE INDEX IF NOT EXISTS idx_purchase_return_items_tenant_id_fk ON public.purchase_return_items (tenant_id);
CREATE INDEX IF NOT EXISTS idx_purchase_returns_branch_id_fk ON public.purchase_returns (branch_id);
CREATE INDEX IF NOT EXISTS idx_purchase_returns_processed_by_fk ON public.purchase_returns (processed_by);
CREATE INDEX IF NOT EXISTS idx_purchases_branch_id_fk ON public.purchases (branch_id);
CREATE INDEX IF NOT EXISTS idx_purchases_supplier_id_fk ON public.purchases (supplier_id);
CREATE INDEX IF NOT EXISTS idx_purchases_user_id_fk ON public.purchases (user_id);
CREATE INDEX IF NOT EXISTS idx_role_permissions_custom_role_id_fk ON public.role_permissions (custom_role_id);
CREATE INDEX IF NOT EXISTS idx_role_permissions_permission_key_fk ON public.role_permissions (permission_key);
CREATE INDEX IF NOT EXISTS idx_role_permissions_tenant_id_fk ON public.role_permissions (tenant_id);
CREATE INDEX IF NOT EXISTS idx_sale_refund_items_product_id_fk ON public.sale_refund_items (product_id);
CREATE INDEX IF NOT EXISTS idx_sale_refund_items_tenant_id_fk ON public.sale_refund_items (tenant_id);
CREATE INDEX IF NOT EXISTS idx_sale_refunds_branch_id_fk ON public.sale_refunds (branch_id);
CREATE INDEX IF NOT EXISTS idx_sale_refunds_cash_session_id_fk ON public.sale_refunds (cash_session_id);
CREATE INDEX IF NOT EXISTS idx_sale_refunds_processed_by_fk ON public.sale_refunds (processed_by);
CREATE INDEX IF NOT EXISTS idx_super_owners_granted_by_fk ON public.super_owners (granted_by);
CREATE INDEX IF NOT EXISTS idx_tenants_owner_id_fk ON public.tenants (owner_id);
CREATE INDEX IF NOT EXISTS idx_user_roles_tenant_id_fk ON public.user_roles (tenant_id);
COMMIT;



-- =====================================================================

-- SOURCE MIGRATION: 20261111000018_optimize_rls_auth_uid_initplans.sql
-- =====================================================================

-- Evaluate auth.uid() once per statement in RLS policy predicates.
-- This preserves each policy's exact boolean logic while avoiding repeated
-- per-row JWT claim evaluation on large scans.
BEGIN;

DO $$
DECLARE
  p record;
  v_using text;
  v_check text;
  v_sql text;
BEGIN
  FOR p IN
    SELECT schemaname, tablename, policyname, qual, with_check
    FROM pg_policies
    WHERE schemaname = 'public'
      AND (
        COALESCE(qual, '') LIKE '%auth.uid()%'
        OR COALESCE(with_check, '') LIKE '%auth.uid()%'
      )
  LOOP
    v_using := CASE
      WHEN p.qual IS NULL THEN NULL
      ELSE replace(p.qual, 'auth.uid()', '(select auth.uid())')
    END;
    v_check := CASE
      WHEN p.with_check IS NULL THEN NULL
      ELSE replace(p.with_check, 'auth.uid()', '(select auth.uid())')
    END;

    v_sql := format('ALTER POLICY %I ON %I.%I', p.policyname, p.schemaname, p.tablename);
    IF v_using IS NOT NULL THEN
      v_sql := v_sql || format(' USING (%s)', v_using);
    END IF;
    IF v_check IS NOT NULL THEN
      v_sql := v_sql || format(' WITH CHECK (%s)', v_check);
    END IF;
    EXECUTE v_sql;
  END LOOP;
END;
$$;

COMMIT;



-- =====================================================================

-- SOURCE MIGRATION: 20261111000019_harden_definer_paths_and_inventory_branch_scope.sql
-- =====================================================================

-- Final SECURITY DEFINER search-path hardening and strict warehouse branch scope.
BEGIN;

CREATE OR REPLACE FUNCTION public.adjust_inventory_balance(
  _tenant_id uuid,
  _product_id uuid,
  _branch_id uuid,
  _target_quantity numeric,
  _reason text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $$
DECLARE
  v_current numeric(14,3);
  v_delta numeric(14,3);
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  IF _tenant_id IS NULL OR _product_id IS NULL OR _branch_id IS NULL
     OR _target_quantity IS NULL OR _target_quantity < 0
     OR _target_quantity > 999999999 OR _target_quantity = 'NaN'::numeric THEN
    RAISE EXCEPTION 'Target inventory quantity is invalid' USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.branches
    WHERE id = _branch_id AND tenant_id = _tenant_id AND is_active = true
  ) THEN
    RAISE EXCEPTION 'Branch does not belong to the requested tenant or is inactive'
      USING ERRCODE = '23503';
  END IF;

  IF NOT (
    private.is_tenant_admin(auth.uid(), _tenant_id)
    OR EXISTS (
      SELECT 1 FROM public.user_roles
      WHERE user_id = auth.uid()
        AND tenant_id = _tenant_id
        AND role = 'warehouse'
        AND branch_id = _branch_id
    )
  ) THEN
    RAISE EXCEPTION 'You cannot adjust inventory in this branch'
      USING ERRCODE = '42501';
  END IF;

  PERFORM 1
  FROM public.products
  WHERE id = _product_id AND tenant_id = _tenant_id AND is_active = true
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Product does not belong to the requested tenant or is inactive'
      USING ERRCODE = '23503';
  END IF;

  SELECT quantity INTO v_current
  FROM public.inventory
  WHERE tenant_id = _tenant_id AND product_id = _product_id AND branch_id = _branch_id
  FOR UPDATE;
  IF NOT FOUND THEN v_current := 0; END IF;

  v_delta := _target_quantity - v_current;
  IF v_delta <> 0 THEN
    PERFORM public.apply_stock_change(_tenant_id, _product_id, _branch_id, v_delta);
    INSERT INTO public.inventory_transactions (
      tenant_id, product_id, branch_id, user_id, txn_type, quantity, reason
    ) VALUES (
      _tenant_id, _product_id, _branch_id, auth.uid(), 'adjust', v_delta,
      COALESCE(NULLIF(btrim(_reason), ''), 'تعديل يدوي')
    );
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.adjust_inventory_balance(uuid, uuid, uuid, numeric, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.adjust_inventory_balance(uuid, uuid, uuid, numeric, text) TO authenticated, service_role;

-- Pin pg_catalog first for every remaining SECURITY DEFINER entry point.
ALTER FUNCTION public.assign_invoice_no() SET search_path = pg_catalog, public, pg_temp;
ALTER FUNCTION public.bootstrap_first_super_owner(uuid) SET search_path = pg_catalog, public, pg_temp;
ALTER FUNCTION public.clone_role_permissions(uuid, uuid, public.app_role, uuid) SET search_path = pg_catalog, public, pg_temp;
ALTER FUNCTION public.create_tenant_with_owner(text, text, numeric) SET search_path = pg_catalog, public, pg_temp;
ALTER FUNCTION public.handle_new_user() SET search_path = pg_catalog, public, pg_temp;
ALTER FUNCTION public.log_audit_change() SET search_path = pg_catalog, public, pg_temp;
ALTER FUNCTION public.on_purchase_item_insert() SET search_path = pg_catalog, public, pg_temp;
ALTER FUNCTION public.on_sale_item_insert() SET search_path = pg_catalog, public, pg_temp;
ALTER FUNCTION public.prevent_leave_self_approval() SET search_path = pg_catalog, public, pg_temp;
ALTER FUNCTION public.reject_payroll_run(uuid, uuid, text, uuid) SET search_path = pg_catalog, public, pg_temp;
ALTER FUNCTION public.replace_user_role_in_tenant(uuid, uuid, public.app_role, uuid, uuid) SET search_path = pg_catalog, public, pg_temp;
ALTER FUNCTION public.touch_last_login() SET search_path = pg_catalog, public, pg_temp;
ALTER FUNCTION public.transfer_user_role_branch(uuid, uuid, uuid) SET search_path = pg_catalog, public, pg_temp;

ALTER FUNCTION private.can_access_branch(uuid, uuid, uuid) SET search_path = pg_catalog, public, private, pg_temp;
ALTER FUNCTION private.has_role(uuid, uuid, public.app_role) SET search_path = pg_catalog, public, private, pg_temp;
ALTER FUNCTION private.is_tenant_admin(uuid, uuid) SET search_path = pg_catalog, public, private, pg_temp;
ALTER FUNCTION private.is_tenant_member(uuid, uuid) SET search_path = pg_catalog, public, private, pg_temp;

COMMIT;



-- =====================================================================

-- SOURCE MIGRATION: 20261111000020_super_owner_return_visibility.sql
-- =====================================================================

-- Preserve global support visibility for super owners on newly introduced return records.
BEGIN;

ALTER POLICY "Members view refunds in accessible branches"
ON public.sale_refunds
USING (
  public.is_super_owner((select auth.uid()))
  OR private.can_access_branch((select auth.uid()), tenant_id, branch_id)
);

ALTER POLICY "Members view refund items via refund"
ON public.sale_refund_items
USING (
  public.is_super_owner((select auth.uid()))
  OR EXISTS (
    SELECT 1 FROM public.sale_refunds r
    WHERE r.id = refund_id AND r.tenant_id = sale_refund_items.tenant_id
      AND private.can_access_branch((select auth.uid()), r.tenant_id, r.branch_id)
  )
);

ALTER POLICY "Members view supplier returns in accessible branches"
ON public.purchase_returns
USING (
  public.is_super_owner((select auth.uid()))
  OR private.can_access_branch((select auth.uid()), tenant_id, branch_id)
);

ALTER POLICY "Members view supplier return items via return"
ON public.purchase_return_items
USING (
  public.is_super_owner((select auth.uid()))
  OR EXISTS (
    SELECT 1 FROM public.purchase_returns r
    WHERE r.id = purchase_return_id AND r.tenant_id = purchase_return_items.tenant_id
      AND private.can_access_branch((select auth.uid()), r.tenant_id, r.branch_id)
  )
);

COMMIT;



-- =====================================================================

-- SOURCE MIGRATION: 20261111000021_enforce_tenant_scoped_foreign_keys.sql
-- =====================================================================

-- Enforce tenant consistency for every single-column FK whose parent is tenant-scoped.
-- Existing data was audited before rollout; all checked relationships were clean.
BEGIN;

CREATE OR REPLACE FUNCTION private.enforce_same_tenant_foreign_key()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $$
DECLARE
  v_parent_id uuid;
  v_tenant_id uuid;
  v_parent_matches boolean;
BEGIN
  v_parent_id := NULLIF(to_jsonb(NEW)->>TG_ARGV[1], '')::uuid;
  IF v_parent_id IS NULL THEN
    RETURN NEW;
  END IF;

  v_tenant_id := NULLIF(to_jsonb(NEW)->>'tenant_id', '')::uuid;
  IF v_tenant_id IS NULL THEN
    RAISE EXCEPTION 'Tenant id is required for tenant-scoped reference on %.%', TG_TABLE_SCHEMA, TG_TABLE_NAME
      USING ERRCODE = '23514';
  END IF;

  EXECUTE format(
    'SELECT EXISTS (SELECT 1 FROM public.%I WHERE %I = $1 AND tenant_id = $2)',
    TG_ARGV[0], TG_ARGV[2]
  )
  INTO v_parent_matches
  USING v_parent_id, v_tenant_id;

  IF NOT v_parent_matches THEN
    RAISE EXCEPTION 'Tenant mismatch: %.% must reference a row in the same tenant',
      TG_TABLE_NAME, TG_ARGV[1]
      USING ERRCODE = '23503';
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.enforce_same_tenant_foreign_key() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.enforce_same_tenant_foreign_key() TO service_role;

DO $$
DECLARE
  c record;
  v_trigger_name text;
BEGIN
  FOR c IN
    SELECT con.conname, con.conrelid, con.confrelid,
           child_ns.nspname AS child_schema, child.relname AS child_table,
           parent.relname AS parent_table,
           child_att.attname AS child_column,
           parent_att.attname AS parent_column
    FROM pg_constraint con
    JOIN pg_class child ON child.oid = con.conrelid
    JOIN pg_namespace child_ns ON child_ns.oid = child.relnamespace
    JOIN pg_class parent ON parent.oid = con.confrelid
    JOIN pg_namespace parent_ns ON parent_ns.oid = parent.relnamespace
    JOIN pg_attribute child_att ON child_att.attrelid = con.conrelid AND child_att.attnum = con.conkey[1]
    JOIN pg_attribute parent_att ON parent_att.attrelid = con.confrelid AND parent_att.attnum = con.confkey[1]
    WHERE con.contype = 'f'
      AND child_ns.nspname = 'public'
      AND parent_ns.nspname = 'public'
      AND cardinality(con.conkey) = 1
      AND child_att.attname <> 'tenant_id'
      AND EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid=con.conrelid AND a.attname='tenant_id' AND NOT a.attisdropped)
      AND EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid=con.confrelid AND a.attname='tenant_id' AND NOT a.attisdropped)
  LOOP
    v_trigger_name := left('trg_tenant_fk_' || c.conname, 60);
    EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I.%I', v_trigger_name, c.child_schema, c.child_table);
    EXECUTE format(
      'CREATE TRIGGER %I BEFORE INSERT OR UPDATE OF %I, tenant_id ON %I.%I FOR EACH ROW EXECUTE FUNCTION private.enforce_same_tenant_foreign_key(%L, %L, %L)',
      v_trigger_name, c.child_column, c.child_schema, c.child_table,
      c.parent_table, c.child_column, c.parent_column
    );
  END LOOP;
END;
$$;

COMMIT;


-- =====================================================================

-- SOURCE MIGRATION: 20261111000022_grant_private_tenant_trigger_execute.sql
-- =====================================================================

-- Trigger functions are invoked by table triggers for authenticated DML.
-- The private schema is not exposed through PostgREST; direct calls are not valid
-- because trigger functions can only run in trigger context.
GRANT EXECUTE ON FUNCTION private.enforce_same_tenant_foreign_key() TO authenticated, service_role;



-- =====================================================================

-- SOURCE MIGRATION: 20261111000023_least_privilege_return_api_and_defaults.sql
-- =====================================================================

-- Explicit least-privilege grants for return ledgers and safe defaults for future API objects.
BEGIN;

REVOKE ALL ON TABLE
  public.sale_refunds,
  public.sale_refund_items,
  public.purchase_returns,
  public.purchase_return_items
FROM anon, authenticated;

GRANT SELECT ON TABLE
  public.sale_refunds,
  public.sale_refund_items,
  public.purchase_returns,
  public.purchase_return_items
TO authenticated, service_role;

REVOKE ALL ON TABLE public.sales_profitability FROM anon;
GRANT SELECT ON TABLE public.sales_profitability TO authenticated, service_role;

-- Prevent future public objects from becoming Data API reachable by default.
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public
  REVOKE ALL ON TABLES FROM anon, authenticated, service_role;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public
  REVOKE ALL ON SEQUENCES FROM anon, authenticated, service_role;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public
  REVOKE ALL ON FUNCTIONS FROM anon, authenticated, service_role;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres
  REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;

COMMIT;


-- =====================================================================

-- SOURCE MIGRATION: 20261111000024_read_only_profitability_view.sql
-- =====================================================================

-- The profitability view is read-only by design; expose SELECT only.
BEGIN;
REVOKE ALL ON TABLE public.sales_profitability FROM anon, authenticated, service_role;
GRANT SELECT ON TABLE public.sales_profitability TO authenticated, service_role;
COMMIT;



-- =====================================================================

-- SOURCE MIGRATION: 20261111000025_immutable_tenant_scope_and_branch_memberships.sql
-- =====================================================================

-- Tenant ownership is immutable after creation. Profiles are excluded because
-- the first-tenant bootstrap assigns their initial tenant_id.
BEGIN;

CREATE OR REPLACE FUNCTION private.prevent_tenant_scope_reassignment()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $$
BEGIN
  IF OLD.tenant_id IS NOT NULL AND NEW.tenant_id IS DISTINCT FROM OLD.tenant_id THEN
    RAISE EXCEPTION 'A record cannot be reassigned to another tenant'
      USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.prevent_tenant_scope_reassignment() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.prevent_tenant_scope_reassignment() TO service_role;

DO $$
DECLARE
  t record;
  trigger_name text;
BEGIN
  FOR t IN
    SELECT c.relname
    FROM pg_class c
    JOIN pg_namespace n ON n.oid=c.relnamespace
    WHERE n.nspname='public' AND c.relkind='r' AND c.relname <> 'profiles'
      AND EXISTS (
        SELECT 1 FROM pg_attribute a
        WHERE a.attrelid=c.oid AND a.attname='tenant_id' AND NOT a.attisdropped
      )
  LOOP
    trigger_name := 'trg_immutable_tenant_scope';
    EXECUTE format('DROP TRIGGER IF EXISTS %I ON public.%I', trigger_name, t.relname);
    EXECUTE format(
      'CREATE TRIGGER %I BEFORE UPDATE OF tenant_id ON public.%I FOR EACH ROW EXECUTE FUNCTION private.prevent_tenant_scope_reassignment()',
      trigger_name, t.relname
    );
  END LOOP;
END;
$$;

-- These two optional branch references do not currently have foreign keys.
-- Validate them with the same tenant-scoped trigger used for FK-backed columns.
DROP TRIGGER IF EXISTS trg_tenant_fk_user_roles_branch_id ON public.user_roles;
CREATE TRIGGER trg_tenant_fk_user_roles_branch_id
BEFORE INSERT OR UPDATE OF branch_id, tenant_id ON public.user_roles
FOR EACH ROW EXECUTE FUNCTION private.enforce_same_tenant_foreign_key('branches', 'branch_id', 'id');

DROP TRIGGER IF EXISTS trg_tenant_fk_profiles_branch_id ON public.profiles;
CREATE TRIGGER trg_tenant_fk_profiles_branch_id
BEFORE INSERT OR UPDATE OF branch_id, tenant_id ON public.profiles
FOR EACH ROW EXECUTE FUNCTION private.enforce_same_tenant_foreign_key('branches', 'branch_id', 'id');

DROP TRIGGER IF EXISTS trg_tenant_fk_employees_user_id ON public.employees;
CREATE TRIGGER trg_tenant_fk_employees_user_id
BEFORE INSERT OR UPDATE OF user_id, tenant_id ON public.employees
FOR EACH ROW EXECUTE FUNCTION private.enforce_same_tenant_foreign_key('profiles', 'user_id', 'id');

COMMIT;



-- =====================================================================

-- SOURCE MIGRATION: 20261111000026_strict_tenant_immutability.sql
-- =====================================================================

-- Tighten tenant immutability: only a profile's first assignment may move NULL -> tenant.
BEGIN;

CREATE OR REPLACE FUNCTION private.prevent_tenant_scope_reassignment()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $$
BEGIN
  IF NEW.tenant_id IS DISTINCT FROM OLD.tenant_id THEN
    RAISE EXCEPTION 'A record cannot be reassigned to another tenant'
      USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION private.prevent_profile_tenant_reassignment()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $$
BEGIN
  IF OLD.tenant_id IS NOT NULL AND NEW.tenant_id IS DISTINCT FROM OLD.tenant_id THEN
    RAISE EXCEPTION 'A profile cannot be reassigned after its first tenant assignment'
      USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.prevent_tenant_scope_reassignment() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.prevent_profile_tenant_reassignment() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.prevent_tenant_scope_reassignment() TO service_role;
GRANT EXECUTE ON FUNCTION private.prevent_profile_tenant_reassignment() TO service_role;

DROP TRIGGER IF EXISTS trg_immutable_tenant_scope ON public.profiles;
CREATE TRIGGER trg_immutable_tenant_scope
BEFORE UPDATE OF tenant_id ON public.profiles
FOR EACH ROW EXECUTE FUNCTION private.prevent_profile_tenant_reassignment();

COMMIT;



-- =====================================================================

-- SOURCE MIGRATION: 20261111000027_validate_unconstrained_tenant_references.sql
-- =====================================================================

-- Validate non-FK tenant relationships: organization/department scope,
-- user actors/targets, notification audiences, and polymorphic inventory references.
BEGIN;

-- Optional company and department references must remain inside the row's tenant.
DROP TRIGGER IF EXISTS trg_tenant_fk_profiles_company_id ON public.profiles;
CREATE TRIGGER trg_tenant_fk_profiles_company_id
BEFORE INSERT OR UPDATE OF company_id, tenant_id ON public.profiles
FOR EACH ROW EXECUTE FUNCTION private.enforce_same_tenant_foreign_key('companies','company_id','id');
DROP TRIGGER IF EXISTS trg_tenant_fk_profiles_department_id ON public.profiles;
CREATE TRIGGER trg_tenant_fk_profiles_department_id
BEFORE INSERT OR UPDATE OF department_id, tenant_id ON public.profiles
FOR EACH ROW EXECUTE FUNCTION private.enforce_same_tenant_foreign_key('departments','department_id','id');

DROP TRIGGER IF EXISTS trg_tenant_fk_user_roles_company_id ON public.user_roles;
CREATE TRIGGER trg_tenant_fk_user_roles_company_id
BEFORE INSERT OR UPDATE OF company_id, tenant_id ON public.user_roles
FOR EACH ROW EXECUTE FUNCTION private.enforce_same_tenant_foreign_key('companies','company_id','id');
DROP TRIGGER IF EXISTS trg_tenant_fk_user_roles_department_id ON public.user_roles;
CREATE TRIGGER trg_tenant_fk_user_roles_department_id
BEFORE INSERT OR UPDATE OF department_id, tenant_id ON public.user_roles
FOR EACH ROW EXECUTE FUNCTION private.enforce_same_tenant_foreign_key('departments','department_id','id');

CREATE OR REPLACE FUNCTION private.enforce_tenant_user_membership()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $$
DECLARE
  v_user_id uuid;
  v_tenant_id uuid;
BEGIN
  v_user_id := NULLIF(to_jsonb(NEW)->>TG_ARGV[0], '')::uuid;
  v_tenant_id := NULLIF(to_jsonb(NEW)->>'tenant_id', '')::uuid;
  IF v_user_id IS NULL OR v_tenant_id IS NULL THEN
    RETURN NEW;
  END IF;

  IF EXISTS (SELECT 1 FROM public.super_owners WHERE user_id=v_user_id) THEN
    RETURN NEW;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.user_roles
    WHERE user_id=v_user_id AND tenant_id=v_tenant_id
  ) THEN
    RAISE EXCEPTION 'User reference must belong to the same tenant'
      USING ERRCODE = '23503';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION private.enforce_tenant_user_membership() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.enforce_tenant_user_membership() TO authenticated, service_role;

DO $$
DECLARE
  item record;
  trigger_name text;
BEGIN
  FOR item IN
    SELECT table_name, column_name
    FROM information_schema.columns
    WHERE table_schema='public'
      AND data_type='uuid'
      AND column_name IN (
        'user_id','cashier_id','created_by','approved_by','granted_by',
        'hired_by','processed_by'
      )
      AND table_name IN (
        'audit_logs','bonuses','cash_sessions','deductions','employees',
        'expenses','inventory_transactions','leave_requests','login_history',
        'notifications','payroll_runs','profiles','purchases','sale_refunds',
        'sales','purchase_returns','user_permission_overrides','user_roles'
      )
      AND EXISTS (
        SELECT 1 FROM information_schema.columns t
        WHERE t.table_schema='public' AND t.table_name=columns.table_name
          AND t.column_name='tenant_id'
      )
      AND NOT (table_name='user_roles' AND column_name='user_id')
  LOOP
    trigger_name := left('trg_tenant_user_' || item.table_name || '_' || item.column_name, 60);
    EXECUTE format('DROP TRIGGER IF EXISTS %I ON public.%I', trigger_name, item.table_name);
    EXECUTE format(
      'CREATE TRIGGER %I BEFORE INSERT OR UPDATE OF %I, tenant_id ON public.%I FOR EACH ROW EXECUTE FUNCTION private.enforce_tenant_user_membership(%L)',
      trigger_name, item.column_name, item.table_name, item.column_name
    );
  END LOOP;
END;
$$;

CREATE OR REPLACE FUNCTION private.enforce_notification_audience_tenant()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $$
DECLARE
  v_matches boolean;
BEGIN
  IF NEW.audience_id IS NULL THEN
    IF NEW.audience_type IN ('branch','department','user') THEN
      RAISE EXCEPTION 'This notification audience requires an audience id'
        USING ERRCODE = '22023';
    END IF;
    RETURN NEW;
  END IF;

  IF NEW.tenant_id IS NULL THEN
    RAISE EXCEPTION 'Targeted notifications require a tenant'
      USING ERRCODE = '22023';
  END IF;

  CASE NEW.audience_type
    WHEN 'branch' THEN
      SELECT EXISTS (SELECT 1 FROM public.branches WHERE id=NEW.audience_id AND tenant_id=NEW.tenant_id) INTO v_matches;
    WHEN 'department' THEN
      SELECT EXISTS (SELECT 1 FROM public.departments WHERE id=NEW.audience_id AND tenant_id=NEW.tenant_id) INTO v_matches;
    WHEN 'user' THEN
      SELECT EXISTS (SELECT 1 FROM public.user_roles WHERE user_id=NEW.audience_id AND tenant_id=NEW.tenant_id) INTO v_matches;
    ELSE
      v_matches := false;
  END CASE;

  IF NOT v_matches THEN
    RAISE EXCEPTION 'Notification audience does not belong to the selected tenant'
      USING ERRCODE = '23503';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION private.enforce_notification_audience_tenant() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.enforce_notification_audience_tenant() TO authenticated, service_role;
DROP TRIGGER IF EXISTS trg_notification_audience_tenant ON public.notifications;
CREATE TRIGGER trg_notification_audience_tenant
BEFORE INSERT OR UPDATE OF audience_type, audience_id, tenant_id ON public.notifications
FOR EACH ROW EXECUTE FUNCTION private.enforce_notification_audience_tenant();

CREATE OR REPLACE FUNCTION private.enforce_inventory_reference_tenant()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $$
DECLARE
  v_matches boolean;
BEGIN
  IF NEW.reference_id IS NULL OR NEW.reference_type IS NULL THEN
    RETURN NEW;
  END IF;

  CASE NEW.reference_type
    WHEN 'sale_refund' THEN
      SELECT EXISTS (SELECT 1 FROM public.sale_refunds WHERE id=NEW.reference_id AND tenant_id=NEW.tenant_id) INTO v_matches;
    WHEN 'purchase_return' THEN
      SELECT EXISTS (SELECT 1 FROM public.purchase_returns WHERE id=NEW.reference_id AND tenant_id=NEW.tenant_id) INTO v_matches;
    WHEN 'sale' THEN
      SELECT EXISTS (SELECT 1 FROM public.sales WHERE id=NEW.reference_id AND tenant_id=NEW.tenant_id) INTO v_matches;
    WHEN 'purchase' THEN
      SELECT EXISTS (SELECT 1 FROM public.purchases WHERE id=NEW.reference_id AND tenant_id=NEW.tenant_id) INTO v_matches;
    ELSE
      RETURN NEW;
  END CASE;

  IF NOT v_matches THEN
    RAISE EXCEPTION 'Inventory transaction reference does not belong to the selected tenant'
      USING ERRCODE = '23503';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION private.enforce_inventory_reference_tenant() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.enforce_inventory_reference_tenant() TO authenticated, service_role;
DROP TRIGGER IF EXISTS trg_inventory_reference_tenant ON public.inventory_transactions;
CREATE TRIGGER trg_inventory_reference_tenant
BEFORE INSERT OR UPDATE OF reference_type, reference_id, tenant_id ON public.inventory_transactions
FOR EACH ROW EXECUTE FUNCTION private.enforce_inventory_reference_tenant();

COMMIT;



-- =====================================================================

-- SOURCE MIGRATION: 20261111000028_validate_notification_receipts.sql
-- =====================================================================

-- A notification receipt must belong to a user in the notification's tenant.
BEGIN;

CREATE OR REPLACE FUNCTION private.enforce_notification_read_tenant()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $$
DECLARE
  v_tenant_id uuid;
BEGIN
  SELECT tenant_id INTO v_tenant_id
  FROM public.notifications
  WHERE id = NEW.notification_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Notification does not exist' USING ERRCODE = '23503';
  END IF;

  IF EXISTS (SELECT 1 FROM public.super_owners WHERE user_id=NEW.user_id) THEN
    RETURN NEW;
  END IF;

  IF v_tenant_id IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.user_roles
    WHERE user_id=NEW.user_id AND tenant_id=v_tenant_id
  ) THEN
    RAISE EXCEPTION 'Notification reader must belong to the notification tenant'
      USING ERRCODE = '23503';
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.enforce_notification_read_tenant() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.enforce_notification_read_tenant() TO authenticated, service_role;

DROP TRIGGER IF EXISTS trg_notification_read_tenant ON public.notification_reads;
CREATE TRIGGER trg_notification_read_tenant
BEFORE INSERT OR UPDATE OF notification_id, user_id ON public.notification_reads
FOR EACH ROW EXECUTE FUNCTION private.enforce_notification_read_tenant();

COMMIT;



-- =====================================================================

-- SOURCE MIGRATION: 20261111000029_validate_role_notification_audiences.sql
-- =====================================================================

-- Validate role-targeted notifications when an explicit audience user is supplied.
CREATE OR REPLACE FUNCTION private.enforce_notification_audience_tenant()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $$
DECLARE
  v_matches boolean;
BEGIN
  IF NEW.audience_id IS NULL THEN
    IF NEW.audience_type IN ('branch','department','user') THEN
      RAISE EXCEPTION 'This notification audience requires an audience id'
        USING ERRCODE = '22023';
    END IF;
    RETURN NEW;
  END IF;

  IF NEW.tenant_id IS NULL THEN
    RAISE EXCEPTION 'Targeted notifications require a tenant'
      USING ERRCODE = '22023';
  END IF;

  CASE NEW.audience_type
    WHEN 'branch' THEN
      SELECT EXISTS (SELECT 1 FROM public.branches WHERE id=NEW.audience_id AND tenant_id=NEW.tenant_id) INTO v_matches;
    WHEN 'department' THEN
      SELECT EXISTS (SELECT 1 FROM public.departments WHERE id=NEW.audience_id AND tenant_id=NEW.tenant_id) INTO v_matches;
    WHEN 'user' THEN
      SELECT EXISTS (SELECT 1 FROM public.user_roles WHERE user_id=NEW.audience_id AND tenant_id=NEW.tenant_id) INTO v_matches;
    WHEN 'owner' THEN
      SELECT EXISTS (SELECT 1 FROM public.user_roles WHERE user_id=NEW.audience_id AND tenant_id=NEW.tenant_id AND role='owner') INTO v_matches;
    WHEN 'manager' THEN
      SELECT EXISTS (SELECT 1 FROM public.user_roles WHERE user_id=NEW.audience_id AND tenant_id=NEW.tenant_id AND role='manager') INTO v_matches;
    ELSE
      v_matches := false;
  END CASE;

  IF NOT v_matches THEN
    RAISE EXCEPTION 'Notification audience does not belong to the selected tenant and audience type'
      USING ERRCODE = '23503';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION private.enforce_notification_audience_tenant() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.enforce_notification_audience_tenant() TO authenticated, service_role;



-- =====================================================================

-- SOURCE MIGRATION: 20261111000030_prevent_cash_refund_overdraw.sql
-- =====================================================================

-- Do not allow a cash refund to overdraw the open cashier drawer.
BEGIN;

CREATE OR REPLACE FUNCTION private.prevent_cash_refund_overdraw()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $$
DECLARE
  v_session public.cash_sessions%ROWTYPE;
  v_available numeric(12,2);
BEGIN
  IF NEW.refund_method <> 'cash' OR COALESCE(NEW.total,0) <= 0 THEN
    RETURN NEW;
  END IF;

  IF NEW.cash_session_id IS NULL THEN
    RAISE EXCEPTION 'Cash refunds must be linked to an open cashier session'
      USING ERRCODE = '55000';
  END IF;

  SELECT * INTO v_session
  FROM public.cash_sessions
  WHERE id=NEW.cash_session_id
    AND tenant_id=NEW.tenant_id
    AND branch_id=NEW.branch_id
    AND status='open'
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Cash refund session is missing, closed, or belongs to another branch'
      USING ERRCODE = '55000';
  END IF;

  SELECT round(
    v_session.opening_balance
    + COALESCE((
      SELECT sum(p.amount)
      FROM public.payments p
      JOIN public.sales s ON s.id=p.sale_id
      WHERE s.session_id=v_session.id
        AND s.tenant_id=v_session.tenant_id
        AND s.status IN ('completed','refunded')
        AND p.method='cash'
    ),0)
    - COALESCE((
      SELECT sum(r.total)
      FROM public.sale_refunds r
      WHERE r.cash_session_id=v_session.id
        AND r.tenant_id=v_session.tenant_id
        AND r.refund_method='cash'
        AND r.id IS DISTINCT FROM NEW.id
    ),0),2
  ) INTO v_available;

  IF NEW.total > v_available THEN
    RAISE EXCEPTION 'Cash refund exceeds the available drawer balance (available: %, requested: %)',
      v_available, NEW.total
      USING ERRCODE = '23514';
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.prevent_cash_refund_overdraw() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.prevent_cash_refund_overdraw() TO authenticated, service_role;

DROP TRIGGER IF EXISTS trg_prevent_cash_refund_overdraw ON public.sale_refunds;
CREATE TRIGGER trg_prevent_cash_refund_overdraw
BEFORE INSERT OR UPDATE OF total, refund_method, cash_session_id, tenant_id, branch_id
ON public.sale_refunds
FOR EACH ROW EXECUTE FUNCTION private.prevent_cash_refund_overdraw();

COMMIT;



-- =====================================================================

-- SOURCE MIGRATION: 20261111000031_add_purchase_returned_status.sql
-- =====================================================================

-- Add an explicit terminal state for a purchase whose full quantity was returned.
ALTER TYPE public.purchase_status ADD VALUE IF NOT EXISTS 'returned';


-- =====================================================================

-- SOURCE MIGRATION: 20261111000032_mark_fully_returned_purchases.sql
-- =====================================================================

-- Mark a purchase as returned only after every received quantity has been returned.
BEGIN;

CREATE OR REPLACE FUNCTION private.mark_fully_returned_purchase()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $$
DECLARE
  v_purchase_id uuid;
  v_purchased_quantity numeric(14,3);
  v_returned_quantity numeric(14,3);
BEGIN
  SELECT purchase_id INTO v_purchase_id
  FROM public.purchase_items
  WHERE id=NEW.purchase_item_id AND tenant_id=NEW.tenant_id;

  IF v_purchase_id IS NULL THEN
    RAISE EXCEPTION 'Purchase item not found for returned line'
      USING ERRCODE = '23503';
  END IF;

  SELECT COALESCE(sum(pi.quantity),0)
    INTO v_purchased_quantity
  FROM public.purchase_items pi
  WHERE pi.purchase_id=v_purchase_id AND pi.tenant_id=NEW.tenant_id;

  SELECT COALESCE(sum(pri.quantity),0)
    INTO v_returned_quantity
  FROM public.purchase_return_items pri
  JOIN public.purchase_returns pr ON pr.id=pri.purchase_return_id
  WHERE pr.purchase_id=v_purchase_id AND pr.tenant_id=NEW.tenant_id;

  IF v_purchased_quantity > 0 AND v_returned_quantity >= v_purchased_quantity THEN
    UPDATE public.purchases
       SET status='returned', updated_at=now()
     WHERE id=v_purchase_id AND tenant_id=NEW.tenant_id AND status='received';
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.mark_fully_returned_purchase() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.mark_fully_returned_purchase() TO service_role;

DROP TRIGGER IF EXISTS trg_mark_fully_returned_purchase ON public.purchase_return_items;
CREATE TRIGGER trg_mark_fully_returned_purchase
AFTER INSERT ON public.purchase_return_items
FOR EACH ROW EXECUTE FUNCTION private.mark_fully_returned_purchase();

COMMIT;



-- =====================================================================

-- SOURCE MIGRATION: 20261111000033_require_active_branch_for_sales_and_sessions.sql
-- =====================================================================

-- Prevent opening cash sessions or recording new sales in inactive branches.
BEGIN;

CREATE OR REPLACE FUNCTION private.enforce_active_branch_for_operation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $$
DECLARE
  v_tenant_id uuid;
  v_branch_id uuid;
BEGIN
  v_tenant_id := NULLIF(to_jsonb(NEW)->>'tenant_id','')::uuid;
  v_branch_id := NULLIF(to_jsonb(NEW)->>'branch_id','')::uuid;

  IF v_tenant_id IS NULL OR v_branch_id IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.branches
    WHERE id=v_branch_id AND tenant_id=v_tenant_id AND is_active=true
  ) THEN
    RAISE EXCEPTION 'New sales and cash sessions require an active branch in the same tenant'
      USING ERRCODE = '23503';
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.enforce_active_branch_for_operation() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.enforce_active_branch_for_operation() TO service_role;

DROP TRIGGER IF EXISTS trg_sales_active_branch ON public.sales;
CREATE TRIGGER trg_sales_active_branch
BEFORE INSERT ON public.sales
FOR EACH ROW EXECUTE FUNCTION private.enforce_active_branch_for_operation();

DROP TRIGGER IF EXISTS trg_cash_sessions_active_branch ON public.cash_sessions;
CREATE TRIGGER trg_cash_sessions_active_branch
BEFORE INSERT ON public.cash_sessions
FOR EACH ROW EXECUTE FUNCTION private.enforce_active_branch_for_operation();

COMMIT;

-- =====================================================================

-- SOURCE MIGRATION: 20261111000034_allow_super_owners_tenant_admin_rls.sql
-- =====================================================================

CREATE OR REPLACE FUNCTION private.is_tenant_admin(_user_id uuid, _tenant_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'private', 'pg_temp'
AS $function$
  SELECT
    EXISTS (
      SELECT 1
      FROM public.super_owners so
      WHERE so.user_id = _user_id
    )
    OR EXISTS (
      SELECT 1
      FROM public.user_roles ur
      WHERE ur.user_id = _user_id
        AND ur.tenant_id = _tenant_id
        AND ur.role IN ('owner', 'manager')
    );
$function$;

-- =====================================================================

-- SOURCE MIGRATION: 20261111030810_prevent_negative_inventory_bootstrap.sql
-- =====================================================================

-- Prevent negative stock from being created when a product has no inventory row.
-- Existing negative balances are preserved for physical reconciliation; NOT VALID
-- enforces the constraint for every new or updated row without rewriting history.

DO $migration$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_constraint
    WHERE conname = 'inventory_quantity_nonnegative'
      AND conrelid = 'public.inventory'::regclass
  ) THEN
    ALTER TABLE public.inventory
      ADD CONSTRAINT inventory_quantity_nonnegative
      CHECK (quantity >= 0 AND quantity <> 'NaN'::numeric) NOT VALID;
  END IF;
END
$migration$;

CREATE OR REPLACE FUNCTION public.apply_stock_change(
  _tenant_id uuid,
  _product_id uuid,
  _branch_id uuid,
  _delta numeric
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE
  v_rows integer;
  v_current_quantity numeric(14,3);
BEGIN
  IF _tenant_id IS NULL OR _product_id IS NULL OR _branch_id IS NULL OR _delta IS NULL
     OR _delta = 'NaN'::numeric OR abs(_delta) > 999999999 THEN
    RAISE EXCEPTION 'Invalid stock change request' USING ERRCODE = '22023';
  END IF;

  PERFORM 1
  FROM public.products
  WHERE id = _product_id AND tenant_id = _tenant_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Product does not belong to the requested tenant' USING ERRCODE = '23503';
  END IF;

  PERFORM 1
  FROM public.branches
  WHERE id = _branch_id AND tenant_id = _tenant_id
  FOR KEY SHARE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Branch does not belong to the requested tenant' USING ERRCODE = '23503';
  END IF;

  IF _delta < 0 THEN
    SELECT quantity
    INTO v_current_quantity
    FROM public.inventory
    WHERE tenant_id = _tenant_id
      AND product_id = _product_id
      AND branch_id = _branch_id
    FOR UPDATE;

    IF NOT FOUND OR v_current_quantity + _delta < 0 THEN
      RAISE EXCEPTION 'Insufficient stock or inventory record missing' USING ERRCODE = '23514';
    END IF;
  END IF;

  INSERT INTO public.inventory (tenant_id, product_id, branch_id, quantity, updated_at)
  VALUES (_tenant_id, _product_id, _branch_id, _delta, now())
  ON CONFLICT (product_id, branch_id) DO UPDATE
    SET quantity = public.inventory.quantity + EXCLUDED.quantity,
        updated_at = now()
    WHERE public.inventory.tenant_id = EXCLUDED.tenant_id
      AND public.inventory.quantity + EXCLUDED.quantity >= 0;

  GET DIAGNOSTICS v_rows = ROW_COUNT;
  IF v_rows = 0 THEN
    RAISE EXCEPTION 'Insufficient stock or inventory tenant mismatch' USING ERRCODE = '23514';
  END IF;
END;
$function$;

-- SOURCE MIGRATION: 20261111033000_enforce_role_permissions.sql
-- Enforce the permission catalogue at the database boundary.
-- Restrictive policies are ANDed with existing tenant/branch isolation policies.
BEGIN;

DO $permission_gates$
DECLARE
  r record;
  v_cmd text;
  v_key text;
  v_policy text;
BEGIN
  FOR r IN SELECT * FROM (VALUES
    ('attendance', 'hr.attendance.view', 'hr.attendance.manage', 'hr.attendance.manage', 'hr.attendance.manage'),
    ('audit_logs', 'audit.view', NULL, NULL, NULL),
    ('bonuses', 'hr.compensation.view', 'hr.compensation.manage', 'hr.compensation.manage', 'hr.compensation.manage'),
    ('branches', 'branches.view', 'branches.create', 'branches.edit', 'branches.delete'),
    ('cash_sessions', 'cash.view', 'cash.open', 'cash.close', NULL),
    ('categories', 'categories.view', 'categories.manage', 'categories.manage', 'categories.manage'),
    ('companies', 'companies.view', 'companies.manage', 'companies.manage', 'companies.manage'),
    ('custom_roles', 'roles.view', 'roles.manage', 'roles.manage', 'roles.manage'),
    ('customers', 'customers.view', 'customers.manage', 'customers.manage', 'customers.manage'),
    ('deductions', 'hr.compensation.view', 'hr.compensation.manage', 'hr.compensation.manage', 'hr.compensation.manage'),
    ('departments', 'departments.view', 'departments.manage', 'departments.manage', 'departments.manage'),
    ('employees', 'hr.employees.view', 'hr.employees.manage', 'hr.employees.manage', 'hr.employees.manage'),
    ('employment_types', 'employment_types.view', 'employment_types.manage', 'employment_types.manage', 'employment_types.manage'),
    ('expense_categories', 'expenses.view', 'expense_categories.manage', 'expense_categories.manage', 'expense_categories.manage'),
    ('expenses', 'expenses.view', 'expenses.manage', 'expenses.manage', 'expenses.manage'),
    ('inventory', 'inventory.view', 'inventory.adjust', 'inventory.adjust', 'inventory.adjust'),
    ('inventory_transactions', 'inventory.movements.view', 'inventory.adjust', NULL, NULL),
    ('job_titles', 'job_titles.view', 'job_titles.manage', 'job_titles.manage', 'job_titles.manage'),
    ('leave_requests', 'hr.leaves.view', NULL, NULL, NULL),
    ('leave_types', 'hr.leaves.view', 'hr.manage', 'hr.manage', 'hr.manage'),
    ('login_history', 'login_history.view', NULL, NULL, NULL),
    ('notifications', 'notifications.view', 'notifications.manage', 'notifications.manage', 'notifications.manage'),
    ('payments', 'sales.view', 'pos.create_sale', 'sales.approve', 'sales.delete'),
    ('payroll_items', 'hr.payroll.view', 'payroll.run', 'payroll.approve', 'payroll.approve'),
    ('payroll_runs', 'hr.payroll.view', 'payroll.run', 'payroll.approve', 'payroll.approve'),
    ('products', 'products.view', 'products.create', 'products.edit', 'products.delete'),
    ('purchase_items', 'purchases.view', 'purchases.create', 'purchases.edit', 'purchases.delete'),
    ('purchase_return_items', 'purchases.view', 'purchases.manage', 'purchases.manage', 'purchases.manage'),
    ('purchase_returns', 'purchases.view', 'purchases.manage', 'purchases.manage', 'purchases.manage'),
    ('purchases', 'purchases.view', 'purchases.create', 'purchases.edit', 'purchases.delete'),
    ('role_permissions', 'roles.view', 'roles.manage', 'roles.manage', 'roles.manage'),
    ('sale_items', 'sales.view', 'pos.create_sale', 'sales.approve', 'sales.delete'),
    ('sale_refund_items', 'sales.view', 'sales.refund', 'sales.refund', 'sales.refund'),
    ('sale_refunds', 'sales.view', 'sales.refund', 'sales.refund', 'sales.refund'),
    ('sales', 'sales.view', 'pos.create_sale', 'sales.approve', 'sales.delete'),
    ('suppliers', 'suppliers.view', 'suppliers.manage', 'suppliers.manage', 'suppliers.manage'),
    ('user_permission_overrides', 'permissions.view', 'permissions.manage', 'permissions.manage', 'permissions.manage')
  ) AS m(table_name, select_key, insert_key, update_key, delete_key)
  LOOP
    IF to_regclass(format('public.%I', r.table_name)) IS NULL THEN CONTINUE; END IF;
    IF NOT EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema='public' AND table_name=r.table_name AND column_name='tenant_id'
    ) THEN CONTINUE; END IF;
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', r.table_name);
    FOREACH v_cmd IN ARRAY ARRAY['select','insert','update','delete'] LOOP
      v_key := CASE v_cmd
        WHEN 'select' THEN r.select_key
        WHEN 'insert' THEN r.insert_key
        WHEN 'update' THEN r.update_key
        ELSE r.delete_key
      END;
      IF v_key IS NULL THEN CONTINUE; END IF;
      v_policy := 'permission_gate_' || r.table_name || '_' || v_cmd;
      EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I', v_policy, r.table_name);
      IF v_cmd='select' THEN
        IF r.table_name='role_permissions' THEN
          EXECUTE format('CREATE POLICY %I ON public.%I AS RESTRICTIVE FOR SELECT TO authenticated USING (tenant_id IS NULL OR public.has_permission((select auth.uid()), tenant_id, %L))', v_policy, r.table_name, v_key);
        ELSIF r.table_name='employees' THEN
          EXECUTE format('CREATE POLICY %I ON public.%I AS RESTRICTIVE FOR SELECT TO authenticated USING (user_id = (select auth.uid()) OR public.has_permission((select auth.uid()), tenant_id, %L))', v_policy, r.table_name, v_key);
        ELSIF r.table_name IN ('attendance','bonuses','deductions','leave_requests','payroll_items') THEN
          EXECUTE format('CREATE POLICY %I ON public.%I AS RESTRICTIVE FOR SELECT TO authenticated USING (EXISTS (SELECT 1 FROM public.employees e WHERE e.id = %I.employee_id AND e.tenant_id = %I.tenant_id AND e.user_id = (select auth.uid())) OR public.has_permission((select auth.uid()), tenant_id, %L))', v_policy, r.table_name, r.table_name, r.table_name, v_key);
        ELSIF r.table_name='login_history' THEN
          EXECUTE format('CREATE POLICY %I ON public.%I AS RESTRICTIVE FOR SELECT TO authenticated USING (user_id = (select auth.uid()) OR public.has_permission((select auth.uid()), tenant_id, %L))', v_policy, r.table_name, v_key);
        ELSIF r.table_name='user_permission_overrides' THEN
          EXECUTE format('CREATE POLICY %I ON public.%I AS RESTRICTIVE FOR SELECT TO authenticated USING (user_id = (select auth.uid()) OR public.has_permission((select auth.uid()), tenant_id, %L))', v_policy, r.table_name, v_key);
        ELSE
          EXECUTE format('CREATE POLICY %I ON public.%I AS RESTRICTIVE FOR SELECT TO authenticated USING (public.has_permission((select auth.uid()), tenant_id, %L))', v_policy, r.table_name, v_key);
        END IF;
      ELSIF v_cmd='insert' THEN
        EXECUTE format('CREATE POLICY %I ON public.%I AS RESTRICTIVE FOR INSERT TO authenticated WITH CHECK (public.has_permission((select auth.uid()), tenant_id, %L))', v_policy, r.table_name, v_key);
      ELSIF v_cmd='update' THEN
        EXECUTE format('CREATE POLICY %I ON public.%I AS RESTRICTIVE FOR UPDATE TO authenticated USING (public.has_permission((select auth.uid()), tenant_id, %L)) WITH CHECK (public.has_permission((select auth.uid()), tenant_id, %L))', v_policy, r.table_name, v_key, v_key);
      ELSE
        EXECUTE format('CREATE POLICY %I ON public.%I AS RESTRICTIVE FOR DELETE TO authenticated USING (public.has_permission((select auth.uid()), tenant_id, %L))', v_policy, r.table_name, v_key);
      END IF;
    END LOOP;
  END LOOP;
END
$permission_gates$;


-- Broaden only tenant/branch-scoped permissive access; restrictive permission gates above remain authoritative.
DO $permission_scopes$
DECLARE
  r record;
  v_cmd text;
  v_expr text;
  v_policy text;
BEGIN
  FOR r IN SELECT * FROM (VALUES
    ('audit_logs', 'private.is_tenant_member((select auth.uid()), tenant_id)', NULL, NULL, NULL),
    ('branches', 'private.is_tenant_member((select auth.uid()), tenant_id)', 'private.is_tenant_member((select auth.uid()), tenant_id)', 'private.is_tenant_member((select auth.uid()), tenant_id)', 'private.is_tenant_member((select auth.uid()), tenant_id)'),
    ('categories', 'private.is_tenant_member((select auth.uid()), tenant_id)', 'private.is_tenant_member((select auth.uid()), tenant_id)', 'private.is_tenant_member((select auth.uid()), tenant_id)', 'private.is_tenant_member((select auth.uid()), tenant_id)'),
    ('companies', 'private.is_tenant_member((select auth.uid()), tenant_id)', 'private.is_tenant_member((select auth.uid()), tenant_id)', 'private.is_tenant_member((select auth.uid()), tenant_id)', 'private.is_tenant_member((select auth.uid()), tenant_id)'),
    ('customers', 'private.is_tenant_member((select auth.uid()), tenant_id)', 'private.is_tenant_member((select auth.uid()), tenant_id)', 'private.is_tenant_member((select auth.uid()), tenant_id)', 'private.is_tenant_member((select auth.uid()), tenant_id)'),
    ('custom_roles', 'private.is_tenant_member((select auth.uid()), tenant_id)', 'private.is_tenant_member((select auth.uid()), tenant_id)', 'private.is_tenant_member((select auth.uid()), tenant_id)', 'private.is_tenant_member((select auth.uid()), tenant_id)'),
    ('departments', 'private.is_tenant_member((select auth.uid()), tenant_id) AND (branch_id IS NULL OR private.can_access_branch((select auth.uid()), tenant_id, branch_id))', 'private.is_tenant_member((select auth.uid()), tenant_id) AND (branch_id IS NULL OR private.can_access_branch((select auth.uid()), tenant_id, branch_id))', 'private.is_tenant_member((select auth.uid()), tenant_id) AND (branch_id IS NULL OR private.can_access_branch((select auth.uid()), tenant_id, branch_id))', 'private.is_tenant_member((select auth.uid()), tenant_id) AND (branch_id IS NULL OR private.can_access_branch((select auth.uid()), tenant_id, branch_id))'),
    ('employment_types', 'private.is_tenant_member((select auth.uid()), tenant_id)', 'private.is_tenant_member((select auth.uid()), tenant_id)', 'private.is_tenant_member((select auth.uid()), tenant_id)', 'private.is_tenant_member((select auth.uid()), tenant_id)'),
    ('expense_categories', 'private.is_tenant_member((select auth.uid()), tenant_id)', 'private.is_tenant_member((select auth.uid()), tenant_id)', 'private.is_tenant_member((select auth.uid()), tenant_id)', 'private.is_tenant_member((select auth.uid()), tenant_id)'),
    ('expenses', 'private.can_access_branch((select auth.uid()), tenant_id, branch_id)', 'user_id = (select auth.uid()) AND private.can_access_branch((select auth.uid()), tenant_id, branch_id)', 'private.can_access_branch((select auth.uid()), tenant_id, branch_id)', 'private.can_access_branch((select auth.uid()), tenant_id, branch_id)'),
    ('inventory', 'private.can_access_branch((select auth.uid()), tenant_id, branch_id)', 'private.can_access_branch((select auth.uid()), tenant_id, branch_id)', 'private.can_access_branch((select auth.uid()), tenant_id, branch_id)', 'private.can_access_branch((select auth.uid()), tenant_id, branch_id)'),
    ('inventory_transactions', 'private.can_access_branch((select auth.uid()), tenant_id, branch_id)', 'private.can_access_branch((select auth.uid()), tenant_id, branch_id)', NULL, NULL),
    ('job_titles', 'private.is_tenant_member((select auth.uid()), tenant_id)', 'private.is_tenant_member((select auth.uid()), tenant_id)', 'private.is_tenant_member((select auth.uid()), tenant_id)', 'private.is_tenant_member((select auth.uid()), tenant_id)'),
    ('login_history', 'private.is_tenant_member((select auth.uid()), tenant_id)', NULL, NULL, NULL),
    ('employees', 'private.is_tenant_member((select auth.uid()), tenant_id) AND (branch_id IS NULL OR private.can_access_branch((select auth.uid()), tenant_id, branch_id))', 'private.is_tenant_member((select auth.uid()), tenant_id) AND (branch_id IS NULL OR private.can_access_branch((select auth.uid()), tenant_id, branch_id))', 'private.is_tenant_member((select auth.uid()), tenant_id) AND (branch_id IS NULL OR private.can_access_branch((select auth.uid()), tenant_id, branch_id))', 'private.is_tenant_member((select auth.uid()), tenant_id) AND (branch_id IS NULL OR private.can_access_branch((select auth.uid()), tenant_id, branch_id))'),
    ('attendance', 'EXISTS (SELECT 1 FROM public.employees e WHERE e.id = attendance.employee_id AND e.tenant_id = attendance.tenant_id AND (e.user_id = (select auth.uid()) OR e.branch_id IS NULL OR private.can_access_branch((select auth.uid()), e.tenant_id, e.branch_id)))', 'EXISTS (SELECT 1 FROM public.employees e WHERE e.id = attendance.employee_id AND e.tenant_id = attendance.tenant_id AND (e.branch_id IS NULL OR private.can_access_branch((select auth.uid()), e.tenant_id, e.branch_id)))', 'EXISTS (SELECT 1 FROM public.employees e WHERE e.id = attendance.employee_id AND e.tenant_id = attendance.tenant_id AND (e.branch_id IS NULL OR private.can_access_branch((select auth.uid()), e.tenant_id, e.branch_id)))', 'EXISTS (SELECT 1 FROM public.employees e WHERE e.id = attendance.employee_id AND e.tenant_id = attendance.tenant_id AND (e.branch_id IS NULL OR private.can_access_branch((select auth.uid()), e.tenant_id, e.branch_id)))'),
    ('bonuses', 'EXISTS (SELECT 1 FROM public.employees e WHERE e.id = bonuses.employee_id AND e.tenant_id = bonuses.tenant_id AND (e.user_id = (select auth.uid()) OR e.branch_id IS NULL OR private.can_access_branch((select auth.uid()), e.tenant_id, e.branch_id)))', 'EXISTS (SELECT 1 FROM public.employees e WHERE e.id = bonuses.employee_id AND e.tenant_id = bonuses.tenant_id AND (e.branch_id IS NULL OR private.can_access_branch((select auth.uid()), e.tenant_id, e.branch_id)))', 'EXISTS (SELECT 1 FROM public.employees e WHERE e.id = bonuses.employee_id AND e.tenant_id = bonuses.tenant_id AND (e.branch_id IS NULL OR private.can_access_branch((select auth.uid()), e.tenant_id, e.branch_id)))', 'EXISTS (SELECT 1 FROM public.employees e WHERE e.id = bonuses.employee_id AND e.tenant_id = bonuses.tenant_id AND (e.branch_id IS NULL OR private.can_access_branch((select auth.uid()), e.tenant_id, e.branch_id)))'),
    ('deductions', 'EXISTS (SELECT 1 FROM public.employees e WHERE e.id = deductions.employee_id AND e.tenant_id = deductions.tenant_id AND (e.user_id = (select auth.uid()) OR e.branch_id IS NULL OR private.can_access_branch((select auth.uid()), e.tenant_id, e.branch_id)))', 'EXISTS (SELECT 1 FROM public.employees e WHERE e.id = deductions.employee_id AND e.tenant_id = deductions.tenant_id AND (e.branch_id IS NULL OR private.can_access_branch((select auth.uid()), e.tenant_id, e.branch_id)))', 'EXISTS (SELECT 1 FROM public.employees e WHERE e.id = deductions.employee_id AND e.tenant_id = deductions.tenant_id AND (e.branch_id IS NULL OR private.can_access_branch((select auth.uid()), e.tenant_id, e.branch_id)))', 'EXISTS (SELECT 1 FROM public.employees e WHERE e.id = deductions.employee_id AND e.tenant_id = deductions.tenant_id AND (e.branch_id IS NULL OR private.can_access_branch((select auth.uid()), e.tenant_id, e.branch_id)))'),
    ('leave_types', 'private.is_tenant_member((select auth.uid()), tenant_id)', 'private.is_tenant_member((select auth.uid()), tenant_id)', 'private.is_tenant_member((select auth.uid()), tenant_id)', 'private.is_tenant_member((select auth.uid()), tenant_id)'),
    ('leave_requests', 'EXISTS (SELECT 1 FROM public.employees e WHERE e.id = leave_requests.employee_id AND e.tenant_id = leave_requests.tenant_id AND (e.user_id = (select auth.uid()) OR e.branch_id IS NULL OR private.can_access_branch((select auth.uid()), e.tenant_id, e.branch_id)))', 'EXISTS (SELECT 1 FROM public.employees e WHERE e.id = leave_requests.employee_id AND e.tenant_id = leave_requests.tenant_id AND e.user_id = (select auth.uid()))', 'EXISTS (SELECT 1 FROM public.employees e WHERE e.id = leave_requests.employee_id AND e.tenant_id = leave_requests.tenant_id AND (e.branch_id IS NULL OR private.can_access_branch((select auth.uid()), e.tenant_id, e.branch_id)))', NULL),
    ('payroll_runs', 'branch_id IS NULL OR private.can_access_branch((select auth.uid()), tenant_id, branch_id)', 'branch_id IS NULL OR private.can_access_branch((select auth.uid()), tenant_id, branch_id)', 'branch_id IS NULL OR private.can_access_branch((select auth.uid()), tenant_id, branch_id)', 'branch_id IS NULL OR private.can_access_branch((select auth.uid()), tenant_id, branch_id)'),
    ('payroll_items', 'EXISTS (SELECT 1 FROM public.payroll_runs r WHERE r.id = payroll_items.payroll_run_id AND r.tenant_id = payroll_items.tenant_id AND (r.branch_id IS NULL OR private.can_access_branch((select auth.uid()), r.tenant_id, r.branch_id))) OR EXISTS (SELECT 1 FROM public.employees e WHERE e.id = payroll_items.employee_id AND e.user_id = (select auth.uid()))', 'EXISTS (SELECT 1 FROM public.payroll_runs r WHERE r.id = payroll_items.payroll_run_id AND r.tenant_id = payroll_items.tenant_id AND (r.branch_id IS NULL OR private.can_access_branch((select auth.uid()), r.tenant_id, r.branch_id)))', 'EXISTS (SELECT 1 FROM public.payroll_runs r WHERE r.id = payroll_items.payroll_run_id AND r.tenant_id = payroll_items.tenant_id AND (r.branch_id IS NULL OR private.can_access_branch((select auth.uid()), r.tenant_id, r.branch_id)))', 'EXISTS (SELECT 1 FROM public.payroll_runs r WHERE r.id = payroll_items.payroll_run_id AND r.tenant_id = payroll_items.tenant_id AND (r.branch_id IS NULL OR private.can_access_branch((select auth.uid()), r.tenant_id, r.branch_id)))'),
    ('products', 'private.is_tenant_member((select auth.uid()), tenant_id)', 'private.is_tenant_member((select auth.uid()), tenant_id)', 'private.is_tenant_member((select auth.uid()), tenant_id)', 'private.is_tenant_member((select auth.uid()), tenant_id)'),
    ('purchases', 'private.can_access_branch((select auth.uid()), tenant_id, branch_id)', 'user_id = (select auth.uid()) AND private.can_access_branch((select auth.uid()), tenant_id, branch_id)', 'private.can_access_branch((select auth.uid()), tenant_id, branch_id)', 'private.can_access_branch((select auth.uid()), tenant_id, branch_id)'),
    ('purchase_items', 'EXISTS (SELECT 1 FROM public.purchases p WHERE p.id = purchase_items.purchase_id AND p.tenant_id = purchase_items.tenant_id AND private.can_access_branch((select auth.uid()), p.tenant_id, p.branch_id))', 'EXISTS (SELECT 1 FROM public.purchases p WHERE p.id = purchase_items.purchase_id AND p.tenant_id = purchase_items.tenant_id AND p.user_id = (select auth.uid()) AND private.can_access_branch((select auth.uid()), p.tenant_id, p.branch_id))', 'EXISTS (SELECT 1 FROM public.purchases p WHERE p.id = purchase_items.purchase_id AND p.tenant_id = purchase_items.tenant_id AND private.can_access_branch((select auth.uid()), p.tenant_id, p.branch_id))', 'EXISTS (SELECT 1 FROM public.purchases p WHERE p.id = purchase_items.purchase_id AND p.tenant_id = purchase_items.tenant_id AND private.can_access_branch((select auth.uid()), p.tenant_id, p.branch_id))'),
    ('purchase_returns', 'private.can_access_branch((select auth.uid()), tenant_id, branch_id)', 'private.can_access_branch((select auth.uid()), tenant_id, branch_id)', 'private.can_access_branch((select auth.uid()), tenant_id, branch_id)', 'private.can_access_branch((select auth.uid()), tenant_id, branch_id)'),
    ('purchase_return_items', 'EXISTS (SELECT 1 FROM public.purchase_returns r WHERE r.id = purchase_return_items.purchase_return_id AND r.tenant_id = purchase_return_items.tenant_id AND private.can_access_branch((select auth.uid()), r.tenant_id, r.branch_id))', 'EXISTS (SELECT 1 FROM public.purchase_returns r WHERE r.id = purchase_return_items.purchase_return_id AND r.tenant_id = purchase_return_items.tenant_id AND private.can_access_branch((select auth.uid()), r.tenant_id, r.branch_id))', 'EXISTS (SELECT 1 FROM public.purchase_returns r WHERE r.id = purchase_return_items.purchase_return_id AND r.tenant_id = purchase_return_items.tenant_id AND private.can_access_branch((select auth.uid()), r.tenant_id, r.branch_id))', 'EXISTS (SELECT 1 FROM public.purchase_returns r WHERE r.id = purchase_return_items.purchase_return_id AND r.tenant_id = purchase_return_items.tenant_id AND private.can_access_branch((select auth.uid()), r.tenant_id, r.branch_id))'),
    ('sales', 'private.can_access_branch((select auth.uid()), tenant_id, branch_id)', 'cashier_id = (select auth.uid()) AND private.can_access_branch((select auth.uid()), tenant_id, branch_id)', 'private.can_access_branch((select auth.uid()), tenant_id, branch_id)', 'private.can_access_branch((select auth.uid()), tenant_id, branch_id)'),
    ('sale_items', 'EXISTS (SELECT 1 FROM public.sales s WHERE s.id = sale_items.sale_id AND s.tenant_id = sale_items.tenant_id AND private.can_access_branch((select auth.uid()), s.tenant_id, s.branch_id))', 'EXISTS (SELECT 1 FROM public.sales s WHERE s.id = sale_items.sale_id AND s.tenant_id = sale_items.tenant_id AND s.cashier_id = (select auth.uid()) AND private.can_access_branch((select auth.uid()), s.tenant_id, s.branch_id))', 'EXISTS (SELECT 1 FROM public.sales s WHERE s.id = sale_items.sale_id AND s.tenant_id = sale_items.tenant_id AND private.can_access_branch((select auth.uid()), s.tenant_id, s.branch_id))', 'EXISTS (SELECT 1 FROM public.sales s WHERE s.id = sale_items.sale_id AND s.tenant_id = sale_items.tenant_id AND private.can_access_branch((select auth.uid()), s.tenant_id, s.branch_id))'),
    ('payments', 'EXISTS (SELECT 1 FROM public.sales s WHERE s.id = payments.sale_id AND s.tenant_id = payments.tenant_id AND private.can_access_branch((select auth.uid()), s.tenant_id, s.branch_id))', 'EXISTS (SELECT 1 FROM public.sales s WHERE s.id = payments.sale_id AND s.tenant_id = payments.tenant_id AND s.cashier_id = (select auth.uid()) AND private.can_access_branch((select auth.uid()), s.tenant_id, s.branch_id))', 'EXISTS (SELECT 1 FROM public.sales s WHERE s.id = payments.sale_id AND s.tenant_id = payments.tenant_id AND private.can_access_branch((select auth.uid()), s.tenant_id, s.branch_id))', 'EXISTS (SELECT 1 FROM public.sales s WHERE s.id = payments.sale_id AND s.tenant_id = payments.tenant_id AND private.can_access_branch((select auth.uid()), s.tenant_id, s.branch_id))'),
    ('sale_refunds', 'private.can_access_branch((select auth.uid()), tenant_id, branch_id)', 'private.can_access_branch((select auth.uid()), tenant_id, branch_id)', 'private.can_access_branch((select auth.uid()), tenant_id, branch_id)', 'private.can_access_branch((select auth.uid()), tenant_id, branch_id)'),
    ('sale_refund_items', 'EXISTS (SELECT 1 FROM public.sale_refunds r WHERE r.id = sale_refund_items.refund_id AND r.tenant_id = sale_refund_items.tenant_id AND private.can_access_branch((select auth.uid()), r.tenant_id, r.branch_id))', 'EXISTS (SELECT 1 FROM public.sale_refunds r WHERE r.id = sale_refund_items.refund_id AND r.tenant_id = sale_refund_items.tenant_id AND private.can_access_branch((select auth.uid()), r.tenant_id, r.branch_id))', 'EXISTS (SELECT 1 FROM public.sale_refunds r WHERE r.id = sale_refund_items.refund_id AND r.tenant_id = sale_refund_items.tenant_id AND private.can_access_branch((select auth.uid()), r.tenant_id, r.branch_id))', 'EXISTS (SELECT 1 FROM public.sale_refunds r WHERE r.id = sale_refund_items.refund_id AND r.tenant_id = sale_refund_items.tenant_id AND private.can_access_branch((select auth.uid()), r.tenant_id, r.branch_id))'),
    ('suppliers', 'private.is_tenant_member((select auth.uid()), tenant_id)', 'private.is_tenant_member((select auth.uid()), tenant_id)', 'private.is_tenant_member((select auth.uid()), tenant_id)', 'private.is_tenant_member((select auth.uid()), tenant_id)')
  ) AS m(table_name, select_scope, insert_scope, update_scope, delete_scope)
  LOOP
    IF to_regclass(format('public.%I', r.table_name)) IS NULL THEN CONTINUE; END IF;
    FOREACH v_cmd IN ARRAY ARRAY['select','insert','update','delete'] LOOP
      v_expr := CASE v_cmd
        WHEN 'select' THEN r.select_scope
        WHEN 'insert' THEN r.insert_scope
        WHEN 'update' THEN r.update_scope
        ELSE r.delete_scope
      END;
      IF v_expr IS NULL THEN CONTINUE; END IF;
      v_policy := 'permission_scope_' || r.table_name || '_' || v_cmd;
      EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I', v_policy, r.table_name);
      IF v_cmd='select' THEN
        EXECUTE format('CREATE POLICY %I ON public.%I AS PERMISSIVE FOR SELECT TO authenticated USING (%s)', v_policy, r.table_name, v_expr);
      ELSIF v_cmd='insert' THEN
        EXECUTE format('CREATE POLICY %I ON public.%I AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (%s)', v_policy, r.table_name, v_expr);
      ELSIF v_cmd='update' THEN
        EXECUTE format('CREATE POLICY %I ON public.%I AS PERMISSIVE FOR UPDATE TO authenticated USING (%s) WITH CHECK (%s)', v_policy, r.table_name, v_expr, v_expr);
      ELSE
        EXECUTE format('CREATE POLICY %I ON public.%I AS PERMISSIVE FOR DELETE TO authenticated USING (%s)', v_policy, r.table_name, v_expr);
      END IF;
    END LOOP;
  END LOOP;
END
$permission_scopes$;



CREATE OR REPLACE FUNCTION public.adjust_inventory_balance(_tenant_id uuid, _product_id uuid, _branch_id uuid, _target_quantity numeric, _reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private', 'pg_temp'
AS $function$
DECLARE
  v_current numeric(14,3);
  v_delta numeric(14,3);
BEGIN

  IF NOT public.has_permission(auth.uid(), _tenant_id, 'inventory.adjust') THEN RAISE EXCEPTION 'Permission denied: inventory.adjust' USING ERRCODE = '42501'; END IF;
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  IF _tenant_id IS NULL OR _product_id IS NULL OR _branch_id IS NULL
     OR _target_quantity IS NULL OR _target_quantity < 0
     OR _target_quantity > 999999999 OR _target_quantity = 'NaN'::numeric THEN
    RAISE EXCEPTION 'Target inventory quantity is invalid' USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.branches
    WHERE id = _branch_id AND tenant_id = _tenant_id AND is_active = true
  ) THEN
    RAISE EXCEPTION 'Branch does not belong to the requested tenant or is inactive'
      USING ERRCODE = '23503';
  END IF;

  IF NOT (
    public.is_super_owner(auth.uid())
    OR private.can_access_branch(auth.uid(), _tenant_id, _branch_id)
  ) THEN
    RAISE EXCEPTION 'You cannot adjust inventory in this branch'
      USING ERRCODE = '42501';
  END IF;

  PERFORM 1
  FROM public.products
  WHERE id = _product_id AND tenant_id = _tenant_id AND is_active = true
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Product does not belong to the requested tenant or is inactive'
      USING ERRCODE = '23503';
  END IF;

  SELECT quantity INTO v_current
  FROM public.inventory
  WHERE tenant_id = _tenant_id AND product_id = _product_id AND branch_id = _branch_id
  FOR UPDATE;
  IF NOT FOUND THEN v_current := 0; END IF;

  v_delta := _target_quantity - v_current;
  IF v_delta <> 0 THEN
    PERFORM public.apply_stock_change(_tenant_id, _product_id, _branch_id, v_delta);
    INSERT INTO public.inventory_transactions (
      tenant_id, product_id, branch_id, user_id, txn_type, quantity, reason
    ) VALUES (
      _tenant_id, _product_id, _branch_id, auth.uid(), 'adjust', v_delta,
      COALESCE(NULLIF(btrim(_reason), ''), 'تعديل يدوي')
    );
  END IF;
END;
$function$;

CREATE OR REPLACE FUNCTION public.close_cash_session(_session_id uuid, _closing_balance numeric)
 RETURNS cash_sessions
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE
  v_session public.cash_sessions%ROWTYPE;
  v_expected numeric(12,2);
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501'; END IF;
  IF _closing_balance IS NULL OR _closing_balance < 0 OR _closing_balance = 'NaN'::numeric THEN
    RAISE EXCEPTION 'Closing balance must be zero or greater' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO v_session FROM public.cash_sessions WHERE id = _session_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Cash session not found' USING ERRCODE = 'P0002'; END IF;
  IF NOT public.has_permission(auth.uid(), v_session.tenant_id, 'cash.close') THEN RAISE EXCEPTION 'Permission denied: cash.close' USING ERRCODE = '42501'; END IF;
  IF v_session.status <> 'open' THEN RAISE EXCEPTION 'Cash session is already closed' USING ERRCODE = '55000'; END IF;
  IF auth.uid() <> v_session.cashier_id AND NOT private.is_tenant_admin(auth.uid(), v_session.tenant_id) THEN
    RAISE EXCEPTION 'You cannot close this cashier session' USING ERRCODE = '42501';
  END IF;
  SELECT round(v_session.opening_balance
      + COALESCE((SELECT sum(p.amount) FROM public.payments p
        JOIN public.sales s ON s.id=p.sale_id
        WHERE s.session_id=v_session.id AND s.tenant_id=v_session.tenant_id
          AND s.status IN ('completed','refunded') AND p.method='cash'),0)
      - COALESCE((SELECT sum(r.total) FROM public.sale_refunds r
        WHERE r.cash_session_id=v_session.id AND r.tenant_id=v_session.tenant_id
          AND r.refund_method='cash'),0), 2)
    INTO v_expected;
  UPDATE public.cash_sessions SET status='closed', closing_balance=_closing_balance,
    expected_cash=v_expected, cash_difference=round(_closing_balance-v_expected,2),
    closed_at=now(), updated_at=now()
  WHERE id=v_session.id RETURNING * INTO v_session;
  RETURN v_session;
END;
$function$;

CREATE OR REPLACE FUNCTION public.create_purchase_return(_tenant_id uuid, _purchase_id uuid, _reason text, _items jsonb)
 RETURNS purchase_returns
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE
  v_purchase public.purchases%ROWTYPE;
  v_line public.purchase_items%ROWTYPE;
  v_item jsonb;
  v_return public.purchase_returns%ROWTYPE;
  v_item_id uuid;
  v_qty numeric(14,3);
  v_prior_qty numeric(14,3);
  v_total numeric(12,2) := 0;
  v_line_total numeric(12,2);
  v_last_product_id uuid;
BEGIN

  IF NOT public.has_permission(auth.uid(), _tenant_id, 'purchases.manage') THEN RAISE EXCEPTION 'Permission denied: purchases.manage' USING ERRCODE = '42501'; END IF;
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501'; END IF;
  IF _tenant_id IS NULL OR _purchase_id IS NULL OR _reason IS NULL OR length(btrim(_reason)) NOT BETWEEN 2 AND 500 THEN
    RAISE EXCEPTION 'Invalid supplier return details' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO v_purchase FROM public.purchases WHERE id = _purchase_id AND tenant_id = _tenant_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Purchase not found in this tenant' USING ERRCODE = 'P0002'; END IF;
  IF v_purchase.status <> 'received' THEN RAISE EXCEPTION 'Only received purchases can be returned' USING ERRCODE = '55000'; END IF;
  IF NOT (
    public.is_super_owner(auth.uid())
    OR private.can_access_branch(auth.uid(), _tenant_id, v_purchase.branch_id)
  ) THEN RAISE EXCEPTION 'You cannot return purchases from this branch' USING ERRCODE = '42501'; END IF;
  IF _items IS NULL OR jsonb_typeof(_items) <> 'array' OR jsonb_array_length(_items) = 0 OR jsonb_array_length(_items) > 300 THEN
    RAISE EXCEPTION 'Return must contain between 1 and 300 items' USING ERRCODE = '22023';
  END IF;
  IF (SELECT count(*) FROM jsonb_array_elements(_items))
     <> (SELECT count(DISTINCT value->>'purchase_item_id') FROM jsonb_array_elements(_items)) THEN
    RAISE EXCEPTION 'A purchase item may appear only once in a return request' USING ERRCODE = '22023';
  END IF;

  FOR v_item IN SELECT value FROM jsonb_array_elements(_items) ORDER BY (value->>'purchase_item_id')::uuid LOOP
    v_item_id := (v_item->>'purchase_item_id')::uuid;
    v_qty := (v_item->>'quantity')::numeric;
    IF v_item_id IS NULL OR v_qty IS NULL OR v_qty <= 0 OR v_qty > 999999.999 THEN
      RAISE EXCEPTION 'Invalid purchase return item or quantity' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO v_line FROM public.purchase_items
    WHERE id = v_item_id AND purchase_id = _purchase_id AND tenant_id = _tenant_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Return item does not belong to this purchase' USING ERRCODE = '23503'; END IF;
    SELECT COALESCE(sum(ri.quantity),0) INTO v_prior_qty
    FROM public.purchase_return_items ri
    JOIN public.purchase_returns r ON r.id = ri.purchase_return_id
    WHERE ri.purchase_item_id = v_item_id AND r.purchase_id = _purchase_id;
    IF v_prior_qty + v_qty > v_line.quantity THEN
      RAISE EXCEPTION 'Return quantity exceeds the remaining purchased quantity for %', v_line.id USING ERRCODE = '23514';
    END IF;
    v_total := v_total + round(v_line.cost_price * v_qty, 2);
  END LOOP;

  INSERT INTO public.purchase_returns (tenant_id, purchase_id, branch_id, processed_by, total, reason)
  VALUES (_tenant_id, _purchase_id, v_purchase.branch_id, auth.uid(), round(v_total,2), btrim(_reason))
  RETURNING * INTO v_return;

  FOR v_item IN SELECT value FROM jsonb_array_elements(_items) ORDER BY (value->>'purchase_item_id')::uuid LOOP
    v_item_id := (v_item->>'purchase_item_id')::uuid;
    v_qty := (v_item->>'quantity')::numeric;
    SELECT * INTO v_line FROM public.purchase_items WHERE id = v_item_id AND purchase_id = _purchase_id AND tenant_id = _tenant_id;
    v_line_total := round(v_line.cost_price * v_qty, 2);

    INSERT INTO public.purchase_return_items (
      tenant_id, purchase_return_id, purchase_item_id, product_id,
      product_name, quantity, cost_price, line_total
    ) VALUES (
      _tenant_id, v_return.id, v_line.id, v_line.product_id,
      COALESCE((SELECT p.name FROM public.products p WHERE p.id=v_line.product_id), 'منتج محذوف'),
      v_qty, v_line.cost_price, v_line_total
    );

    PERFORM public.apply_stock_change(_tenant_id, v_line.product_id, v_purchase.branch_id, -v_qty);
    INSERT INTO public.inventory_transactions (
      tenant_id, product_id, branch_id, user_id, txn_type, quantity,
      reference_type, reference_id, reason
    ) VALUES (
      _tenant_id, v_line.product_id, v_purchase.branch_id, auth.uid(), 'out', -v_qty,
      'purchase_return', v_return.id, 'إرجاع بضاعة إلى المورد'
    );
  END LOOP;
  RETURN v_return;
END;
$function$;

CREATE OR REPLACE FUNCTION public.create_purchase_with_items(_tenant_id uuid, _branch_id uuid, _user_id uuid, _supplier_id uuid, _reference text, _notes text, _items jsonb)
 RETURNS purchases
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE v_item jsonb; v_product_id uuid; v_quantity numeric(14,3); v_cost_price numeric(12,2);
  v_total numeric(12,2) := 0; v_purchase public.purchases%ROWTYPE;
BEGIN

  IF NOT public.has_permission(auth.uid(), _tenant_id, 'purchases.create') THEN RAISE EXCEPTION 'Permission denied: purchases.create' USING ERRCODE = '42501'; END IF;
  IF auth.uid() IS NULL OR auth.uid() <> _user_id THEN RAISE EXCEPTION 'Authenticated purchaser identity mismatch' USING ERRCODE = '42501'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.branches WHERE id = _branch_id AND tenant_id = _tenant_id AND is_active = true) THEN
    RAISE EXCEPTION 'Branch does not belong to the requested tenant or is inactive' USING ERRCODE = '23503';
  END IF;
  IF NOT (
    public.is_super_owner(auth.uid())
    OR private.can_access_branch(auth.uid(), _tenant_id, _branch_id)
  ) THEN RAISE EXCEPTION 'You cannot receive purchases in this branch' USING ERRCODE = '42501'; END IF;
  IF _supplier_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.suppliers WHERE id = _supplier_id AND tenant_id = _tenant_id) THEN
    RAISE EXCEPTION 'Supplier does not belong to the requested tenant' USING ERRCODE = '23503';
  END IF;
  IF _items IS NULL OR jsonb_typeof(_items) <> 'array' OR jsonb_array_length(_items) = 0 OR jsonb_array_length(_items) > 300 THEN
    RAISE EXCEPTION 'Purchase must contain between 1 and 300 items' USING ERRCODE = '22023';
  END IF;
  FOR v_item IN SELECT value FROM jsonb_array_elements(_items) ORDER BY (value->>'product_id')::uuid LOOP
    v_product_id := (v_item->>'product_id')::uuid; v_quantity := (v_item->>'quantity')::numeric; v_cost_price := (v_item->>'cost_price')::numeric;
    IF v_product_id IS NULL OR v_quantity IS NULL OR v_quantity <= 0 OR v_quantity > 999999.999
       OR v_cost_price IS NULL OR v_cost_price < 0 OR v_cost_price = 'NaN'::numeric THEN
      RAISE EXCEPTION 'Invalid purchase quantity or cost price' USING ERRCODE = '22023';
    END IF;
    PERFORM 1 FROM public.products WHERE id = v_product_id AND tenant_id = _tenant_id AND is_active = true FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Purchase product is unavailable or belongs to another tenant' USING ERRCODE = '23503'; END IF;
    v_total := v_total + round(v_quantity * v_cost_price, 2);
  END LOOP;
  INSERT INTO public.purchases (tenant_id, branch_id, supplier_id, user_id, reference, notes, total, status)
  VALUES (_tenant_id, _branch_id, _supplier_id, _user_id, NULLIF(btrim(_reference), ''), NULLIF(btrim(_notes), ''), round(v_total, 2), 'received')
  RETURNING * INTO v_purchase;
  FOR v_item IN SELECT value FROM jsonb_array_elements(_items) ORDER BY (value->>'product_id')::uuid LOOP
    v_product_id := (v_item->>'product_id')::uuid; v_quantity := (v_item->>'quantity')::numeric; v_cost_price := (v_item->>'cost_price')::numeric;
    INSERT INTO public.purchase_items (tenant_id, purchase_id, product_id, quantity, cost_price, line_total)
    VALUES (_tenant_id, v_purchase.id, v_product_id, v_quantity, v_cost_price, round(v_quantity * v_cost_price, 2));
  END LOOP;
  RETURN v_purchase;
END;
$function$;

CREATE OR REPLACE FUNCTION public.create_sale_refund(_tenant_id uuid, _sale_id uuid, _reason text, _refund_method payment_method, _items jsonb)
 RETURNS sale_refunds
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE
  v_sale public.sales%ROWTYPE;
  v_line public.sale_items%ROWTYPE;
  v_item jsonb;
  v_refund public.sale_refunds%ROWTYPE;
  v_sale_item_id uuid;
  v_qty numeric(14,3);
  v_prior_qty numeric(14,3);
  v_prior_subtotal numeric(12,2);
  v_prior_discount numeric(12,2);
  v_prior_tax numeric(12,2);
  v_target_discount numeric(12,2);
  v_target_tax numeric(12,2);
  v_line_subtotal numeric(12,2);
  v_line_discount numeric(12,2);
  v_line_tax numeric(12,2);
  v_line_total numeric(12,2);
  v_restock boolean;
  v_session_id uuid;
  v_is_full boolean := true;
  v_last_item_id uuid;
  v_prior_sale_subtotal numeric(12,2);
  v_prior_sale_discount numeric(12,2);
  v_prior_sale_tax numeric(12,2);
  v_sum_subtotal numeric(12,2);
  v_sum_discount numeric(12,2);
  v_sum_tax numeric(12,2);
BEGIN

  IF NOT public.has_permission(auth.uid(), _tenant_id, 'sales.refund') THEN RAISE EXCEPTION 'Permission denied: sales.refund' USING ERRCODE = '42501'; END IF;
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501'; END IF;
  IF _tenant_id IS NULL OR _sale_id IS NULL OR _reason IS NULL OR length(btrim(_reason)) NOT BETWEEN 2 AND 500
     OR _refund_method IS NULL OR _refund_method NOT IN ('cash','card','transfer') THEN
    RAISE EXCEPTION 'Invalid refund details or payment method' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_sale FROM public.sales
  WHERE id = _sale_id AND tenant_id = _tenant_id
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Sale not found in this tenant' USING ERRCODE = 'P0002'; END IF;
  IF v_sale.status <> 'completed' THEN RAISE EXCEPTION 'Only completed sales can be refunded' USING ERRCODE = '55000'; END IF;
  IF NOT (
    public.is_super_owner(auth.uid())
    OR private.can_access_branch(auth.uid(), _tenant_id, v_sale.branch_id)
  ) THEN
    RAISE EXCEPTION 'You cannot refund sales in this branch' USING ERRCODE = '42501';
  END IF;
  IF _items IS NULL OR jsonb_typeof(_items) <> 'array'
     OR jsonb_array_length(_items) = 0 OR jsonb_array_length(_items) > 300 THEN
    RAISE EXCEPTION 'Refund must contain between 1 and 300 items' USING ERRCODE = '22023';
  END IF;
  IF (SELECT count(*) FROM jsonb_array_elements(_items))
     <> (SELECT count(DISTINCT value->>'sale_item_id') FROM jsonb_array_elements(_items)) THEN
    RAISE EXCEPTION 'A sale item may appear only once in a refund request' USING ERRCODE = '22023';
  END IF;

  IF _refund_method = 'cash' THEN
    SELECT id INTO v_session_id FROM public.cash_sessions
    WHERE tenant_id = _tenant_id AND branch_id = v_sale.branch_id
      AND cashier_id = auth.uid() AND status = 'open'
    ORDER BY opened_at DESC LIMIT 1 FOR UPDATE;
    IF v_session_id IS NULL THEN
      RAISE EXCEPTION 'Open a cash session in this branch before issuing a cash refund' USING ERRCODE = '55000';
    END IF;
  END IF;

  FOR v_item IN
    SELECT value FROM jsonb_array_elements(_items)
    ORDER BY (value->>'sale_item_id')::uuid
  LOOP
    v_sale_item_id := (v_item->>'sale_item_id')::uuid;
    v_qty := (v_item->>'quantity')::numeric;
    v_restock := COALESCE((v_item->>'restock')::boolean, true);
    IF v_sale_item_id IS NULL OR v_qty IS NULL OR v_qty <= 0 OR v_qty > 999999.999 THEN
      RAISE EXCEPTION 'Invalid refund item or quantity' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO v_line FROM public.sale_items
    WHERE id = v_sale_item_id AND sale_id = _sale_id AND tenant_id = _tenant_id
    FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Refund item does not belong to this sale' USING ERRCODE = '23503'; END IF;
    IF v_restock AND v_line.product_id IS NULL THEN
      RAISE EXCEPTION 'A deleted product cannot be restocked; mark this returned item as not restocked' USING ERRCODE = '22023';
    END IF;
    SELECT COALESCE(sum(ri.quantity),0), COALESCE(sum(ri.subtotal_amount),0),
           COALESCE(sum(ri.discount_amount),0), COALESCE(sum(ri.tax_amount),0)
      INTO v_prior_qty, v_prior_subtotal, v_prior_discount, v_prior_tax
    FROM public.sale_refund_items ri
    JOIN public.sale_refunds r ON r.id = ri.refund_id
    WHERE ri.sale_item_id = v_sale_item_id AND r.sale_id = _sale_id;
    IF v_prior_qty + v_qty > v_line.quantity THEN
      RAISE EXCEPTION 'Refund quantity exceeds the remaining quantity for product %', v_line.product_name
        USING ERRCODE = '23514';
    END IF;
  END LOOP;

  SELECT COALESCE(sum(subtotal),0), COALESCE(sum(discount),0), COALESCE(sum(tax_amount),0)
    INTO v_prior_sale_subtotal, v_prior_sale_discount, v_prior_sale_tax
  FROM public.sale_refunds WHERE sale_id = _sale_id;

  IF EXISTS (
    SELECT 1 FROM public.sale_items si
    WHERE si.sale_id = _sale_id
      AND COALESCE((SELECT sum(ri.quantity) FROM public.sale_refund_items ri
        JOIN public.sale_refunds r ON r.id=ri.refund_id WHERE ri.sale_item_id=si.id AND r.sale_id=_sale_id),0)
      + COALESCE((SELECT sum((req.value->>'quantity')::numeric) FROM jsonb_array_elements(_items) AS req(value)
        WHERE req.value->>'sale_item_id'=si.id::text),0) < si.quantity
  ) THEN v_is_full := false; END IF;

  INSERT INTO public.sale_refunds (
    tenant_id, sale_id, branch_id, cash_session_id, processed_by,
    refund_method, subtotal, discount, tax_amount, total, reason
  ) VALUES (
    _tenant_id, _sale_id, v_sale.branch_id, v_session_id, auth.uid(),
    _refund_method, 0, 0, 0, 0, btrim(_reason)
  ) RETURNING * INTO v_refund;

  FOR v_item IN
    SELECT value FROM jsonb_array_elements(_items)
    ORDER BY (value->>'sale_item_id')::uuid
  LOOP
    v_sale_item_id := (v_item->>'sale_item_id')::uuid;
    v_qty := (v_item->>'quantity')::numeric;
    v_restock := COALESCE((v_item->>'restock')::boolean, true);
    SELECT * INTO v_line FROM public.sale_items
    WHERE id = v_sale_item_id AND sale_id = _sale_id AND tenant_id = _tenant_id;

    SELECT COALESCE(sum(ri.quantity),0), COALESCE(sum(ri.subtotal_amount),0),
           COALESCE(sum(ri.discount_amount),0), COALESCE(sum(ri.tax_amount),0)
      INTO v_prior_qty, v_prior_subtotal, v_prior_discount, v_prior_tax
    FROM public.sale_refund_items ri
    JOIN public.sale_refunds r ON r.id = ri.refund_id
    WHERE ri.sale_item_id = v_sale_item_id AND r.sale_id = _sale_id;

    v_target_discount := CASE WHEN v_sale.subtotal = 0 THEN 0
      ELSE round(v_sale.discount * (v_line.line_total / v_sale.subtotal), 2) END;
    v_target_tax := CASE WHEN (v_sale.subtotal - v_sale.discount) = 0 THEN 0
      ELSE round(v_sale.tax_amount * ((v_line.line_total - v_target_discount) /
        (v_sale.subtotal - v_sale.discount)), 2) END;

    IF v_prior_qty + v_qty = v_line.quantity THEN
      v_line_subtotal := v_line.line_total - v_prior_subtotal;
      v_line_discount := v_target_discount - v_prior_discount;
      v_line_tax := v_target_tax - v_prior_tax;
    ELSE
      v_line_subtotal := round(v_line.line_total * v_qty / v_line.quantity, 2);
      v_line_discount := round(v_target_discount * v_qty / v_line.quantity, 2);
      v_line_tax := round(v_target_tax * v_qty / v_line.quantity, 2);
    END IF;
    v_line_total := greatest(v_line_subtotal - v_line_discount + v_line_tax, 0);

    INSERT INTO public.sale_refund_items (
      tenant_id, refund_id, sale_item_id, product_id, product_name,
      quantity, unit_price, cost_price_snapshot, subtotal_amount,
      discount_amount, tax_amount, total_amount, restocked
    ) VALUES (
      _tenant_id, v_refund.id, v_line.id, v_line.product_id, v_line.product_name,
      v_qty, v_line.unit_price, v_line.cost_price_snapshot, v_line_subtotal,
      v_line_discount, v_line_tax, v_line_total, v_restock
    ) RETURNING id INTO v_last_item_id;

    IF v_restock THEN
      PERFORM public.apply_stock_change(_tenant_id, v_line.product_id, v_sale.branch_id, v_qty);
      INSERT INTO public.inventory_transactions (
        tenant_id, product_id, branch_id, user_id, txn_type, quantity,
        reference_type, reference_id, reason
      ) VALUES (
        _tenant_id, v_line.product_id, v_sale.branch_id, auth.uid(), 'refund', v_qty,
        'sale_refund', v_refund.id, 'إرجاع صنف من فاتورة بيع'
      );
    END IF;
  END LOOP;

  IF v_is_full AND v_last_item_id IS NOT NULL THEN
    SELECT COALESCE(sum(subtotal_amount),0), COALESCE(sum(discount_amount),0), COALESCE(sum(tax_amount),0)
      INTO v_sum_subtotal, v_sum_discount, v_sum_tax
    FROM public.sale_refund_items WHERE refund_id = v_refund.id;
    UPDATE public.sale_refund_items
       SET subtotal_amount = subtotal_amount + ((v_sale.subtotal - v_prior_sale_subtotal) - v_sum_subtotal),
           discount_amount = discount_amount + ((v_sale.discount - v_prior_sale_discount) - v_sum_discount),
           tax_amount = tax_amount + ((v_sale.tax_amount - v_prior_sale_tax) - v_sum_tax),
           total_amount = total_amount
             + ((v_sale.subtotal - v_prior_sale_subtotal) - v_sum_subtotal)
             - ((v_sale.discount - v_prior_sale_discount) - v_sum_discount)
             + ((v_sale.tax_amount - v_prior_sale_tax) - v_sum_tax)
     WHERE id = v_last_item_id;
  END IF;

  UPDATE public.sale_refunds r
     SET subtotal = x.subtotal, discount = x.discount, tax_amount = x.tax_amount,
         total = x.subtotal - x.discount + x.tax_amount
    FROM (
      SELECT COALESCE(sum(subtotal_amount),0) subtotal,
             COALESCE(sum(discount_amount),0) discount,
             COALESCE(sum(tax_amount),0) tax_amount
      FROM public.sale_refund_items WHERE refund_id = v_refund.id
    ) x
   WHERE r.id = v_refund.id
  RETURNING * INTO v_refund;

  IF v_refund.total <= 0 THEN RAISE EXCEPTION 'Refund total must be greater than zero' USING ERRCODE = '22023'; END IF;

  IF v_is_full THEN
    UPDATE public.sales SET status = 'refunded', updated_at = now()
    WHERE id = _sale_id AND tenant_id = _tenant_id;
  END IF;

  RETURN v_refund;
END;
$function$;

CREATE OR REPLACE FUNCTION public.create_sale_with_items(_tenant_id uuid, _branch_id uuid, _cashier_id uuid, _session_id uuid, _discount numeric, _payment_method payment_method, _items jsonb)
 RETURNS sales
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE v_tax_rate numeric(5,2); v_subtotal numeric(12,2) := 0; v_discount numeric(12,2);
  v_taxable numeric(12,2); v_tax_amount numeric(12,2); v_total numeric(12,2);
  v_item jsonb; v_product public.products%ROWTYPE; v_product_id uuid; v_quantity numeric(12,3); v_sale public.sales%ROWTYPE;
BEGIN

  IF NOT public.has_permission(auth.uid(), _tenant_id, 'pos.create_sale') THEN RAISE EXCEPTION 'Permission denied: pos.create_sale' USING ERRCODE = '42501'; END IF;
  IF auth.uid() IS NULL OR auth.uid() <> _cashier_id THEN RAISE EXCEPTION 'Authenticated cashier identity mismatch' USING ERRCODE = '42501'; END IF;
  IF NOT private.can_access_branch(auth.uid(), _tenant_id, _branch_id) THEN RAISE EXCEPTION 'You cannot create sales in this branch' USING ERRCODE = '42501'; END IF;
  PERFORM 1 FROM public.cash_sessions cs WHERE cs.id = _session_id AND cs.tenant_id = _tenant_id
    AND cs.branch_id = _branch_id AND cs.cashier_id = _cashier_id AND cs.status = 'open' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'An open cashier session for this branch is required' USING ERRCODE = '55000'; END IF;
  IF _items IS NULL OR jsonb_typeof(_items) <> 'array' OR jsonb_array_length(_items) = 0 OR jsonb_array_length(_items) > 300 THEN
    RAISE EXCEPTION 'Sale must contain between 1 and 300 items' USING ERRCODE = '22023';
  END IF;
  IF _payment_method IS NULL THEN RAISE EXCEPTION 'Payment method is required' USING ERRCODE = '22023'; END IF;
  SELECT tax_rate INTO v_tax_rate FROM public.tenants WHERE id = _tenant_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Tenant not found' USING ERRCODE = 'P0002'; END IF;
  FOR v_item IN SELECT value FROM jsonb_array_elements(_items) ORDER BY (value->>'product_id')::uuid LOOP
    v_product_id := (v_item->>'product_id')::uuid; v_quantity := (v_item->>'quantity')::numeric;
    IF v_product_id IS NULL OR v_quantity IS NULL OR v_quantity <= 0 OR v_quantity > 999999.999 THEN
      RAISE EXCEPTION 'Invalid item quantity or product' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO v_product FROM public.products WHERE id = v_product_id AND tenant_id = _tenant_id AND is_active = true FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Product is unavailable or belongs to another tenant' USING ERRCODE = '23503'; END IF;
    IF v_product.cost_price < 0 OR v_product.sale_price < 0 OR v_product.cost_price = 'NaN'::numeric OR v_product.sale_price = 'NaN'::numeric THEN
      RAISE EXCEPTION 'Product prices cannot be negative or invalid' USING ERRCODE = '22023';
    END IF;
    v_subtotal := v_subtotal + round(v_product.sale_price * v_quantity, 2);
  END LOOP;
  v_discount := COALESCE(_discount, 0);
  IF v_discount < 0 OR v_discount > v_subtotal OR v_discount = 'NaN'::numeric THEN
    RAISE EXCEPTION 'Discount must be between zero and the subtotal' USING ERRCODE = '22023';
  END IF;
  v_taxable := greatest(v_subtotal - v_discount, 0); v_tax_amount := round(v_taxable * (v_tax_rate / 100), 2); v_total := round(v_taxable + v_tax_amount, 2);
  INSERT INTO public.sales (tenant_id, branch_id, cashier_id, session_id, invoice_no, subtotal, discount, tax_amount, total, payment_method)
  VALUES (_tenant_id, _branch_id, _cashier_id, _session_id, 0, v_subtotal, v_discount, v_tax_amount, v_total, _payment_method)
  RETURNING * INTO v_sale;
  FOR v_item IN SELECT value FROM jsonb_array_elements(_items) ORDER BY (value->>'product_id')::uuid LOOP
    v_product_id := (v_item->>'product_id')::uuid; v_quantity := (v_item->>'quantity')::numeric;
    SELECT * INTO v_product FROM public.products WHERE id = v_product_id AND tenant_id = _tenant_id AND is_active = true FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Product became unavailable during checkout' USING ERRCODE = '23503'; END IF;
    INSERT INTO public.sale_items (tenant_id, sale_id, product_id, product_name, quantity, unit_price, tax_rate, line_total, cost_price_snapshot)
    VALUES (_tenant_id, v_sale.id, v_product.id, v_product.name, v_quantity, v_product.sale_price, v_tax_rate,
      round(v_product.sale_price * v_quantity, 2), v_product.cost_price);
  END LOOP;
  INSERT INTO public.payments(tenant_id, sale_id, method, amount) VALUES (_tenant_id, v_sale.id, _payment_method, v_total);
  RETURN v_sale;
END;
$function$;



-- Leave decisions accept either the approval or rejection permission.
DROP POLICY IF EXISTS permission_gate_leave_requests_update_decision ON public.leave_requests;
CREATE POLICY permission_gate_leave_requests_update_decision
ON public.leave_requests AS RESTRICTIVE FOR UPDATE TO authenticated
USING (
  public.has_permission((select auth.uid()), tenant_id, 'hr.leaves.approve')
  OR public.has_permission((select auth.uid()), tenant_id, 'hr.leaves.reject')
  OR (
    status = 'pending'
    AND EXISTS (SELECT 1 FROM public.employees e
      WHERE e.id = leave_requests.employee_id
        AND e.tenant_id = leave_requests.tenant_id
        AND e.user_id = (select auth.uid()))
  )
)
WITH CHECK (
  public.has_permission((select auth.uid()), tenant_id, 'hr.leaves.approve')
  OR public.has_permission((select auth.uid()), tenant_id, 'hr.leaves.reject')
  OR (
    status = 'pending'
    AND EXISTS (SELECT 1 FROM public.employees e
      WHERE e.id = leave_requests.employee_id
        AND e.tenant_id = leave_requests.tenant_id
        AND e.user_id = (select auth.uid()))
  )
);




-- Identity and membership records remain self-readable while staff access is permission-gated.
DROP POLICY IF EXISTS permission_gate_profiles_select ON public.profiles;
CREATE POLICY permission_gate_profiles_select ON public.profiles
AS RESTRICTIVE FOR SELECT TO authenticated
USING (
  id = (select auth.uid())
  OR public.has_permission((select auth.uid()), tenant_id, 'users.view')
);

DROP POLICY IF EXISTS permission_gate_profiles_update ON public.profiles;
CREATE POLICY permission_gate_profiles_update ON public.profiles
AS RESTRICTIVE FOR UPDATE TO authenticated
USING (
  id = (select auth.uid())
  OR public.has_permission((select auth.uid()), tenant_id, 'users.edit')
)
WITH CHECK (
  id = (select auth.uid())
  OR public.has_permission((select auth.uid()), tenant_id, 'users.edit')
);

DROP POLICY IF EXISTS permission_gate_user_roles_select ON public.user_roles;
CREATE POLICY permission_gate_user_roles_select ON public.user_roles
AS RESTRICTIVE FOR SELECT TO authenticated
USING (
  user_id = (select auth.uid())
  OR public.has_permission((select auth.uid()), tenant_id, 'users.view')
);

DROP POLICY IF EXISTS permission_gate_user_roles_insert ON public.user_roles;
CREATE POLICY permission_gate_user_roles_insert ON public.user_roles
AS RESTRICTIVE FOR INSERT TO authenticated
WITH CHECK (
  public.has_permission((select auth.uid()), tenant_id, 'users.create')
  OR public.has_permission((select auth.uid()), tenant_id, 'users.change_role')
);

DROP POLICY IF EXISTS permission_gate_user_roles_update ON public.user_roles;
CREATE POLICY permission_gate_user_roles_update ON public.user_roles
AS RESTRICTIVE FOR UPDATE TO authenticated
USING (public.has_permission((select auth.uid()), tenant_id, 'users.change_role'))
WITH CHECK (public.has_permission((select auth.uid()), tenant_id, 'users.change_role'));

DROP POLICY IF EXISTS permission_gate_user_roles_delete ON public.user_roles;
CREATE POLICY permission_gate_user_roles_delete ON public.user_roles
AS RESTRICTIVE FOR DELETE TO authenticated
USING (public.has_permission((select auth.uid()), tenant_id, 'users.delete'));

DROP POLICY IF EXISTS permission_gate_tenants_select ON public.tenants;
CREATE POLICY permission_gate_tenants_select ON public.tenants
AS RESTRICTIVE FOR SELECT TO authenticated
USING (
  public.has_permission((select auth.uid()), id, 'dashboard.view')
  OR public.is_super_owner((select auth.uid()))
);

DROP POLICY IF EXISTS permission_gate_tenants_update ON public.tenants;
CREATE POLICY permission_gate_tenants_update ON public.tenants
AS RESTRICTIVE FOR UPDATE TO authenticated
USING (public.has_permission((select auth.uid()), id, 'settings.manage'))
WITH CHECK (public.has_permission((select auth.uid()), id, 'settings.manage'));

DROP POLICY IF EXISTS permission_gate_login_history_select ON public.login_history;
CREATE POLICY permission_gate_login_history_select ON public.login_history
AS RESTRICTIVE FOR SELECT TO authenticated
USING (
  user_id = (select auth.uid())
  OR public.has_permission((select auth.uid()), tenant_id, 'login_history.view')
);

DROP POLICY IF EXISTS permission_gate_notification_reads_select ON public.notification_reads;
CREATE POLICY permission_gate_notification_reads_select ON public.notification_reads
AS RESTRICTIVE FOR SELECT TO authenticated
USING (user_id = (select auth.uid()));

DROP POLICY IF EXISTS permission_gate_notification_reads_insert ON public.notification_reads;
CREATE POLICY permission_gate_notification_reads_insert ON public.notification_reads
AS RESTRICTIVE FOR INSERT TO authenticated
WITH CHECK (user_id = (select auth.uid()));

DROP POLICY IF EXISTS permission_gate_notification_reads_update ON public.notification_reads;
CREATE POLICY permission_gate_notification_reads_update ON public.notification_reads
AS RESTRICTIVE FOR UPDATE TO authenticated
USING (user_id = (select auth.uid()))
WITH CHECK (user_id = (select auth.uid()));

DROP POLICY IF EXISTS permission_gate_notification_reads_delete ON public.notification_reads;
CREATE POLICY permission_gate_notification_reads_delete ON public.notification_reads
AS RESTRICTIVE FOR DELETE TO authenticated
USING (user_id = (select auth.uid()));


-- Return the effective permission set for the signed-in member in one round trip.
CREATE OR REPLACE FUNCTION public.get_my_permissions(_tenant_id uuid)
RETURNS text[]
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE
  v_permissions text[];
BEGIN
  IF auth.uid() IS NULL OR _tenant_id IS NULL THEN
    RAISE EXCEPTION 'Authentication and tenant are required' USING ERRCODE = '42501';
  END IF;
  IF NOT (
    public.is_super_owner(auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.user_roles
      WHERE user_id = auth.uid() AND tenant_id = _tenant_id
    )
  ) THEN
    RAISE EXCEPTION 'You are not a member of this tenant' USING ERRCODE = '42501';
  END IF;

  SELECT COALESCE(array_agg(p.key ORDER BY p.key), ARRAY[]::text[])
    INTO v_permissions
  FROM public.permissions p
  WHERE public.has_permission(auth.uid(), _tenant_id, p.key);

  RETURN v_permissions;
END;
$function$;

REVOKE ALL ON FUNCTION public.get_my_permissions(uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.get_my_permissions(uuid) FROM anon;
GRANT EXECUTE ON FUNCTION public.get_my_permissions(uuid) TO authenticated;



-- POS staff need to see the catalog and available stock to prevent overselling.
INSERT INTO public.role_permissions (tenant_id, role_kind, builtin_role, permission_key)
VALUES
  (NULL, 'builtin', 'cashier'::public.app_role, 'categories.view'),
  (NULL, 'builtin', 'cashier'::public.app_role, 'inventory.view'),
  (NULL, 'builtin', 'waiter'::public.app_role, 'categories.view'),
  (NULL, 'builtin', 'waiter'::public.app_role, 'inventory.view'),
  (NULL, 'builtin', 'warehouse'::public.app_role, 'categories.view'),
  (NULL, 'builtin', 'manager'::public.app_role, 'permissions.manage'),
  (NULL, 'builtin', 'accountant'::public.app_role, 'hr.employees.view'),
  (NULL, 'builtin', 'accountant'::public.app_role, 'hr.compensation.view'),
  (NULL, 'builtin', 'accountant'::public.app_role, 'hr.attendance.view')
ON CONFLICT DO NOTHING;

-- Waiters create table orders; they do not own cash sessions or finalize payments.
DELETE FROM public.role_permissions
WHERE tenant_id IS NULL
  AND role_kind = 'builtin'
  AND builtin_role = 'waiter'::public.app_role
  AND permission_key = 'pos.create_sale';


COMMIT;

-- SOURCE MIGRATION: 20261111035000_get_my_permissions_invoker.sql
-- The effective-permissions RPC only reads the caller's own membership and delegates
-- protected permission checks to the narrowly scoped has_permission SECURITY DEFINER.
ALTER FUNCTION public.get_my_permissions(uuid) SECURITY INVOKER;

-- SOURCE MIGRATION: 20261111040000_fix_cashier_pos_checkout_permissions.sql
-- Restore the minimum built-in cashier permissions required by the POS checkout flow.
-- Idempotent: safe to apply more than once. Does not grant administrative permissions.
BEGIN;

INSERT INTO public.role_permissions (tenant_id, role_kind, builtin_role, permission_key)
SELECT NULL, 'builtin', 'cashier'::public.app_role, p.permission_key
FROM (VALUES
  ('pos.view'),
  ('pos.use'),
  ('pos.create_sale'),
  ('sales.view'),
  ('sales.print'),
  ('cash.view'),
  ('cash.open'),
  ('cash.close')
) AS p(permission_key)
WHERE EXISTS (
  SELECT 1 FROM public.permissions catalogue WHERE catalogue.key = p.permission_key
)
ON CONFLICT DO NOTHING;

COMMIT;


-- =====================================================================

-- SOURCE MIGRATION: 20261111232801_restaurant_image_storage_foundation.sql
-- =====================================================================

-- Shared image storage for restaurant products, profiles, branches and promotions.
-- Public read is intentional for catalog/marketing imagery; writes remain tenant-scoped.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('restaurant-assets', 'restaurant-assets', true, 5242880, array['image/jpeg','image/png','image/webp','image/avif'])
on conflict (id) do update set public = excluded.public, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

create policy "Restaurant assets public read" on storage.objects for select to public using (bucket_id = 'restaurant-assets');
create policy "Restaurant assets tenant upload" on storage.objects for insert to authenticated with check (
  bucket_id = 'restaurant-assets' and split_part(name, '/', 1) ~* '^[0-9a-f-]{36}$'
  and (private.is_tenant_admin(auth.uid(), split_part(name, '/', 1)::uuid)
    or (split_part(name, '/', 2) = 'profiles' and split_part(name, '/', 3) = auth.uid()::text and private.is_tenant_member(auth.uid(), split_part(name, '/', 1)::uuid))
    or public.is_super_owner(auth.uid()))
);
create policy "Restaurant assets tenant update" on storage.objects for update to authenticated
using (bucket_id = 'restaurant-assets' and split_part(name, '/', 1) ~* '^[0-9a-f-]{36}$'
  and (private.is_tenant_admin(auth.uid(), split_part(name, '/', 1)::uuid)
    or (split_part(name, '/', 2) = 'profiles' and split_part(name, '/', 3) = auth.uid()::text and private.is_tenant_member(auth.uid(), split_part(name, '/', 1)::uuid))
    or public.is_super_owner(auth.uid())))
with check (bucket_id = 'restaurant-assets' and split_part(name, '/', 1) ~* '^[0-9a-f-]{36}$'
  and (private.is_tenant_admin(auth.uid(), split_part(name, '/', 1)::uuid)
    or (split_part(name, '/', 2) = 'profiles' and split_part(name, '/', 3) = auth.uid()::text and private.is_tenant_member(auth.uid(), split_part(name, '/', 1)::uuid))
    or public.is_super_owner(auth.uid())));
create policy "Restaurant assets tenant delete" on storage.objects for delete to authenticated using (
  bucket_id = 'restaurant-assets' and split_part(name, '/', 1) ~* '^[0-9a-f-]{36}$'
  and (private.is_tenant_admin(auth.uid(), split_part(name, '/', 1)::uuid)
    or (split_part(name, '/', 2) = 'profiles' and split_part(name, '/', 3) = auth.uid()::text and private.is_tenant_member(auth.uid(), split_part(name, '/', 1)::uuid))
    or public.is_super_owner(auth.uid()))
);


-- =====================================================================

-- SOURCE MIGRATION: 20261111233538_marketing_campaigns_management.sql
-- =====================================================================

-- Tenant-scoped promotional campaigns and in-app advertising placements.
create table if not exists public.marketing_campaigns (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  title text not null check (char_length(btrim(title)) between 2 and 120),
  description text not null default '' check (char_length(description) <= 500),
  image_url text,
  target_url text,
  placement text not null default 'dashboard_banner' check (placement in ('dashboard_banner','dashboard_card','pos_promo')),
  status text not null default 'draft' check (status in ('draft','active','paused','archived')),
  starts_at timestamptz,
  ends_at timestamptz,
  sort_order integer not null default 0,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint marketing_campaign_dates_valid check (starts_at is null or ends_at is null or ends_at > starts_at)
);
create index if not exists marketing_campaigns_tenant_status_idx on public.marketing_campaigns (tenant_id, status, sort_order, created_at desc);
alter table public.marketing_campaigns enable row level security;
drop policy if exists "Tenant members read marketing campaigns" on public.marketing_campaigns;
create policy "Tenant members read marketing campaigns" on public.marketing_campaigns for select to authenticated using (private.is_tenant_member(auth.uid(), tenant_id) or public.is_super_owner(auth.uid()));
drop policy if exists "Tenant admins manage marketing campaigns" on public.marketing_campaigns;
create policy "Tenant admins manage marketing campaigns" on public.marketing_campaigns for all to authenticated using (private.is_tenant_admin(auth.uid(), tenant_id) or public.is_super_owner(auth.uid())) with check (private.is_tenant_admin(auth.uid(), tenant_id) or public.is_super_owner(auth.uid()));
drop trigger if exists set_marketing_campaigns_updated_at on public.marketing_campaigns;
create trigger set_marketing_campaigns_updated_at before update on public.marketing_campaigns for each row execute function public.set_updated_at();

-- SOURCE MIGRATION: 20261112002129_supplier_payment_ledger.sql
-- Supplier payment ledger: immutable, tenant- and branch-scoped records.
-- Cash drawer balances are intentionally not modified by this ledger.
begin;

alter table public.suppliers
  add constraint suppliers_id_tenant_unique unique (id, tenant_id);

alter table public.branches
  add constraint branches_id_tenant_unique unique (id, tenant_id);

create table public.supplier_payments (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null,
  branch_id uuid not null,
  supplier_id uuid not null,
  amount numeric(14,2) not null check (amount > 0),
  payment_method text not null check (payment_method in ('cash','card','transfer','cheque','other')),
  reference text,
  notes text,
  paid_at timestamptz not null default now(),
  created_by uuid not null default auth.uid(),
  created_at timestamptz not null default now(),
  constraint supplier_payments_tenant_fkey foreign key (tenant_id) references public.tenants(id) on delete restrict,
  constraint supplier_payments_branch_tenant_fkey foreign key (branch_id, tenant_id) references public.branches(id, tenant_id) on delete restrict,
  constraint supplier_payments_supplier_tenant_fkey foreign key (supplier_id, tenant_id) references public.suppliers(id, tenant_id) on delete restrict,
  constraint supplier_payments_created_by_fkey foreign key (created_by) references auth.users(id) on delete restrict,
  constraint supplier_payments_reference_length check (reference is null or length(reference) <= 120),
  constraint supplier_payments_notes_length check (notes is null or length(notes) <= 1000)
);

create index supplier_payments_tenant_supplier_date_idx
  on public.supplier_payments (tenant_id, supplier_id, paid_at desc, id desc);
create index supplier_payments_branch_date_idx
  on public.supplier_payments (tenant_id, branch_id, paid_at desc);

alter table public.supplier_payments enable row level security;

create policy supplier_payments_select
  on public.supplier_payments for select to authenticated
  using (
    (public.is_super_owner((select auth.uid()))
      or public.has_permission((select auth.uid()), tenant_id, 'suppliers.view'))
    and private.can_access_branch((select auth.uid()), tenant_id, branch_id)
  );

create policy supplier_payments_insert
  on public.supplier_payments for insert to authenticated
  with check (
    created_by = (select auth.uid())
    and (public.is_super_owner((select auth.uid()))
      or public.has_permission((select auth.uid()), tenant_id, 'suppliers.manage'))
    and private.can_access_branch((select auth.uid()), tenant_id, branch_id)
  );

comment on table public.supplier_payments is
  'Immutable supplier payment ledger. Does not mutate cash sessions or accounting cash balances.';

commit;

-- SOURCE MIGRATION: 20261112002432_supplier_ledger_fk_indexes_and_marketing_rls.sql
-- Cover all supplier ledger foreign keys and avoid per-row auth function evaluation in marketing RLS.
begin;

create index supplier_payments_branch_tenant_fk_idx
  on public.supplier_payments (branch_id, tenant_id);
create index supplier_payments_supplier_tenant_fk_idx
  on public.supplier_payments (supplier_id, tenant_id);
create index supplier_payments_created_by_fk_idx
  on public.supplier_payments (created_by);
create index marketing_campaigns_created_by_fk_idx
  on public.marketing_campaigns (created_by);

drop policy if exists "Tenant members read marketing campaigns" on public.marketing_campaigns;
create policy "Tenant members read marketing campaigns"
  on public.marketing_campaigns for select to authenticated
  using (
    private.is_tenant_member((select auth.uid()), tenant_id)
    or public.is_super_owner((select auth.uid()))
  );

drop policy if exists "Tenant admins manage marketing campaigns" on public.marketing_campaigns;
create policy "Tenant admins manage marketing campaigns"
  on public.marketing_campaigns for all to authenticated
  using (
    private.is_tenant_admin((select auth.uid()), tenant_id)
    or public.is_super_owner((select auth.uid()))
  )
  with check (
    private.is_tenant_admin((select auth.uid()), tenant_id)
    or public.is_super_owner((select auth.uid()))
  );

commit;

-- SOURCE MIGRATION: 20261112002832_restrict_supplier_payment_mutations.sql
-- Supplier payment ledger is append-only at the SQL privilege layer as well as by RLS.
begin;
revoke all on table public.supplier_payments from anon, authenticated;
grant select, insert on table public.supplier_payments to authenticated;
commit;

-- SOURCE MIGRATION: 20261112003426_supplier_cash_session_integration.sql
-- Link supplier cash payouts to open cashier sessions and include them in closing balances.
begin;

alter table public.cash_sessions
  add constraint cash_sessions_id_tenant_branch_unique unique (id, tenant_id, branch_id);

alter table public.supplier_payments
  add column cash_session_id uuid,
  add constraint supplier_payments_cash_session_required
    check (payment_method <> 'cash' or cash_session_id is not null),
  add constraint supplier_payments_cash_session_scope_fkey
    foreign key (cash_session_id, tenant_id, branch_id)
    references public.cash_sessions (id, tenant_id, branch_id)
    on delete restrict;

create index supplier_payments_cash_session_idx
  on public.supplier_payments (cash_session_id)
  where cash_session_id is not null;

create or replace function private.validate_supplier_payment_cash_session()
returns trigger
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'private', 'pg_temp'
as $function$
declare
  v_session public.cash_sessions%rowtype;
begin
  if new.payment_method = 'cash' then
    if auth.uid() is null or new.created_by is distinct from auth.uid() then
      raise exception 'Authenticated payment creator mismatch' using errcode = '42501';
    end if;
    if new.cash_session_id is null then
      raise exception 'Cash supplier payments require an open cash session' using errcode = '22023';
    end if;
    select * into v_session
      from public.cash_sessions
     where id = new.cash_session_id
       and tenant_id = new.tenant_id
       and branch_id = new.branch_id
     for update;
    if not found or v_session.status <> 'open' then
      raise exception 'Cash session is not open for this branch' using errcode = '55000';
    end if;
    if v_session.cashier_id <> auth.uid()
       and not private.is_tenant_admin(auth.uid(), new.tenant_id)
       and not public.is_super_owner(auth.uid()) then
      raise exception 'You cannot use another cashier cash session' using errcode = '42501';
    end if;
    if not private.can_access_branch(auth.uid(), new.tenant_id, new.branch_id) then
      raise exception 'You cannot record supplier payments in this branch' using errcode = '42501';
    end if;
  elsif new.cash_session_id is not null then
    raise exception 'Only cash payments may be linked to a cash session' using errcode = '22023';
  end if;
  return new;
end;
$function$;

revoke all on function private.validate_supplier_payment_cash_session() from public, anon, authenticated;
drop trigger if exists validate_supplier_payment_cash_session on public.supplier_payments;
create trigger validate_supplier_payment_cash_session
before insert on public.supplier_payments
for each row execute function private.validate_supplier_payment_cash_session();

create or replace function public.close_cash_session(_session_id uuid, _closing_balance numeric)
returns public.cash_sessions
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'private', 'pg_temp'
as $function$
declare
  v_session public.cash_sessions%rowtype;
  v_expected numeric(12,2);
begin
  if auth.uid() is null then raise exception 'Authentication required' using errcode = '42501'; end if;
  if _closing_balance is null or _closing_balance < 0 or _closing_balance = 'NaN'::numeric then
    raise exception 'Closing balance must be zero or greater' using errcode = '22023';
  end if;
  select * into v_session from public.cash_sessions where id = _session_id for update;
  if not found then raise exception 'Cash session not found' using errcode = 'P0002'; end if;
  if not public.has_permission(auth.uid(), v_session.tenant_id, 'cash.close') then
    raise exception 'Permission denied: cash.close' using errcode = '42501';
  end if;
  if v_session.status <> 'open' then raise exception 'Cash session is already closed' using errcode = '55000'; end if;
  if auth.uid() <> v_session.cashier_id and not private.is_tenant_admin(auth.uid(), v_session.tenant_id) then
    raise exception 'You cannot close this cashier session' using errcode = '42501';
  end if;
  select round(
      v_session.opening_balance
      + coalesce((select sum(p.amount) from public.payments p
        join public.sales s on s.id = p.sale_id
        where s.session_id = v_session.id and s.tenant_id = v_session.tenant_id
          and s.status in ('completed','refunded') and p.method = 'cash'), 0)
      - coalesce((select sum(r.total) from public.sale_refunds r
        where r.cash_session_id = v_session.id and r.tenant_id = v_session.tenant_id
          and r.refund_method = 'cash'), 0)
      - coalesce((select sum(sp.amount) from public.supplier_payments sp
        where sp.cash_session_id = v_session.id and sp.tenant_id = v_session.tenant_id
          and sp.branch_id = v_session.branch_id and sp.payment_method = 'cash'), 0),
      2
    ) into v_expected;
  update public.cash_sessions
     set status = 'closed',
         closing_balance = _closing_balance,
         expected_cash = v_expected,
         cash_difference = round(_closing_balance - v_expected, 2),
         closed_at = now(),
         updated_at = now()
   where id = v_session.id
   returning * into v_session;
  return v_session;
end;
$function$;

revoke all on function public.close_cash_session(uuid, numeric) from public, anon;
grant execute on function public.close_cash_session(uuid, numeric) to authenticated, service_role;

commit;

-- SOURCE MIGRATION: 20261112003745_supplier_cash_session_fk_index.sql
-- Cover the complete composite supplier-payment to cash-session foreign key.
begin;
drop index if exists public.supplier_payments_cash_session_idx;
create index supplier_payments_cash_session_fk_idx
  on public.supplier_payments (cash_session_id, tenant_id, branch_id);
commit;

-- SOURCE MIGRATION: 20261112004325_assignable_custom_roles.sql
-- Make tenant custom roles assignable to team members without inheriting builtin-role grants.
begin;

alter table public.custom_roles
  add constraint custom_roles_id_tenant_unique unique (id, tenant_id);

alter table public.user_roles
  add column custom_role_id uuid,
  add constraint user_roles_custom_role_tenant_fkey
    foreign key (custom_role_id, tenant_id)
    references public.custom_roles (id, tenant_id)
    on delete restrict;

create index user_roles_custom_role_tenant_idx
  on public.user_roles (custom_role_id, tenant_id)
  where custom_role_id is not null;

create or replace function public.has_permission(_user_id uuid, _tenant_id uuid, _permission_key text)
returns boolean
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_override boolean;
  v_custom_role_id uuid;
begin
  if auth.uid() is null or _user_id is distinct from auth.uid()
     or _tenant_id is null or nullif(btrim(_permission_key), '') is null then
    return false;
  end if;
  if public.is_super_owner(auth.uid()) then return true; end if;

  select granted into v_override
    from public.user_permission_overrides
   where user_id = auth.uid() and tenant_id = _tenant_id
     and permission_key = _permission_key
   limit 1;
  if v_override is not null then return v_override; end if;

  select ur.custom_role_id into v_custom_role_id
    from public.user_roles ur
   where ur.user_id = auth.uid() and ur.tenant_id = _tenant_id
   limit 1;

  if v_custom_role_id is not null then
    return exists (
      select 1 from public.role_permissions rp
       where rp.role_kind = 'custom'
         and rp.custom_role_id = v_custom_role_id
         and rp.tenant_id = _tenant_id
         and rp.permission_key = _permission_key
    );
  end if;

  return exists (
    select 1 from public.user_roles ur
    join public.role_permissions rp
      on rp.builtin_role = ur.role and rp.role_kind = 'builtin'
     and (rp.tenant_id = _tenant_id or rp.tenant_id is null)
    where ur.user_id = auth.uid() and ur.tenant_id = _tenant_id
      and rp.permission_key = _permission_key
  );
end;
$function$;

create or replace function public.assign_custom_role_to_user(
  _user_id uuid, _tenant_id uuid, _custom_role_id uuid, _branch_id uuid, _actor_id uuid
)
returns void
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'private', 'pg_temp'
as $function$
declare
  v_target_role public.app_role;
  v_has_target_role boolean := false;
begin
  if auth.uid() is null or _actor_id is distinct from auth.uid() then
    raise exception 'Authenticated actor mismatch' using errcode = '42501';
  end if;
  if not public.has_permission(auth.uid(), _tenant_id, 'roles.manage')
     or not public.has_permission(auth.uid(), _tenant_id, 'users.change_role') then
    raise exception 'Permission denied: roles.manage' using errcode = '42501';
  end if;

  if not exists (select 1 from public.custom_roles where id = _custom_role_id and tenant_id = _tenant_id) then
    raise exception 'Custom role does not belong to this tenant' using errcode = '23503';
  end if;

  select ur.role into v_target_role from public.user_roles ur
   where ur.user_id = _user_id and ur.tenant_id = _tenant_id for update;
  v_has_target_role := found;

  if not v_has_target_role and not exists (
    select 1 from public.profiles p where p.id = _user_id and p.tenant_id = _tenant_id
  ) then
    raise exception 'Target user does not belong to this tenant' using errcode = 'P0002';
  end if;

  if v_has_target_role and v_target_role in ('owner'::public.app_role, 'manager'::public.app_role)
     and not exists (
       select 1 from public.user_roles actor_role
        where actor_role.user_id = auth.uid() and actor_role.tenant_id = _tenant_id
          and actor_role.role = 'owner'::public.app_role
     )
     and not public.is_super_owner(auth.uid()) then
    raise exception 'You cannot change the role of an owner or manager' using errcode = '42501';
  end if;

  if _branch_id is not null and not exists (
    select 1 from public.branches
     where id = _branch_id and tenant_id = _tenant_id and is_active = true
  ) then
    raise exception 'Branch does not belong to the requested tenant or is inactive' using errcode = '23503';
  end if;

  delete from public.user_roles where user_id = _user_id and tenant_id = _tenant_id;
  insert into public.user_roles (user_id, tenant_id, role, branch_id, hired_by, custom_role_id)
  values (_user_id, _tenant_id, 'waiter'::public.app_role, _branch_id, auth.uid(), _custom_role_id);
  update public.profiles set branch_id = _branch_id where id = _user_id and tenant_id = _tenant_id;
end;
$function$;

revoke all on function public.assign_custom_role_to_user(uuid, uuid, uuid, uuid, uuid) from public, anon;
grant execute on function public.assign_custom_role_to_user(uuid, uuid, uuid, uuid, uuid) to authenticated, service_role;

drop policy if exists user_roles_custom_role_insert_guard on public.user_roles;
create policy user_roles_custom_role_insert_guard
  on public.user_roles as restrictive for insert to authenticated
  with check (custom_role_id is null or public.has_permission((select auth.uid()), tenant_id, 'roles.manage'));

drop policy if exists user_roles_custom_role_update_guard on public.user_roles;
create policy user_roles_custom_role_update_guard
  on public.user_roles as restrictive for update to authenticated
  using (custom_role_id is null or public.has_permission((select auth.uid()), tenant_id, 'roles.manage'))
  with check (custom_role_id is null or public.has_permission((select auth.uid()), tenant_id, 'roles.manage'));

commit;

-- SOURCE MIGRATION: 20261112005125_owner_only_custom_role_management.sql
-- Enforce tenant-owner-only custom role assignment even when permission overrides exist.
begin;

create or replace function public.assign_custom_role_to_user(
  _user_id uuid, _tenant_id uuid, _custom_role_id uuid, _branch_id uuid, _actor_id uuid
)
returns void
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'private', 'pg_temp'
as $function$
declare
  v_target_role public.app_role;
  v_has_target_role boolean := false;
begin
  if auth.uid() is null or _actor_id is distinct from auth.uid() then
    raise exception 'Authenticated actor mismatch' using errcode = '42501';
  end if;
  if not public.is_super_owner(auth.uid()) and not exists (
    select 1 from public.user_roles actor_role
     where actor_role.user_id = auth.uid()
       and actor_role.tenant_id = _tenant_id
       and actor_role.role = 'owner'::public.app_role
  ) then
    raise exception 'Only the tenant owner or platform super owner may assign custom roles' using errcode = '42501';
  end if;
  if not public.has_permission(auth.uid(), _tenant_id, 'roles.manage')
     or not public.has_permission(auth.uid(), _tenant_id, 'users.change_role') then
    raise exception 'Permission denied: roles.manage' using errcode = '42501';
  end if;
  if not exists (select 1 from public.custom_roles where id = _custom_role_id and tenant_id = _tenant_id) then
    raise exception 'Custom role does not belong to this tenant' using errcode = '23503';
  end if;

  select ur.role into v_target_role from public.user_roles ur
   where ur.user_id = _user_id and ur.tenant_id = _tenant_id for update;
  v_has_target_role := found;

  if not v_has_target_role and not exists (
    select 1 from public.profiles p where p.id = _user_id and p.tenant_id = _tenant_id
  ) then
    raise exception 'Target user does not belong to this tenant' using errcode = 'P0002';
  end if;

  if v_has_target_role and v_target_role in ('owner'::public.app_role, 'manager'::public.app_role)
     and not exists (
       select 1 from public.user_roles actor_role
        where actor_role.user_id = auth.uid() and actor_role.tenant_id = _tenant_id
          and actor_role.role = 'owner'::public.app_role
     )
     and not public.is_super_owner(auth.uid()) then
    raise exception 'You cannot change the role of an owner or manager' using errcode = '42501';
  end if;

  if _branch_id is not null and not exists (
    select 1 from public.branches
     where id = _branch_id and tenant_id = _tenant_id and is_active = true
  ) then
    raise exception 'Branch does not belong to the requested tenant or is inactive' using errcode = '23503';
  end if;

  delete from public.user_roles where user_id = _user_id and tenant_id = _tenant_id;
  insert into public.user_roles (user_id, tenant_id, role, branch_id, hired_by, custom_role_id)
  values (_user_id, _tenant_id, 'waiter'::public.app_role, _branch_id, auth.uid(), _custom_role_id);
  update public.profiles set branch_id = _branch_id where id = _user_id and tenant_id = _tenant_id;
end;
$function$;

commit;

-- SOURCE MIGRATION: 20261112005250_owner_only_custom_role_mutations.sql
-- Ensure permission overrides cannot turn managers or staff into custom-role administrators.
begin;

drop policy if exists custom_roles_owner_only_insert_guard on public.custom_roles;
create policy custom_roles_owner_only_insert_guard
  on public.custom_roles as restrictive for insert to authenticated
  with check (
    public.is_super_owner((select auth.uid()))
    or private.has_role((select auth.uid()), tenant_id, 'owner'::public.app_role)
  );

drop policy if exists custom_roles_owner_only_update_guard on public.custom_roles;
create policy custom_roles_owner_only_update_guard
  on public.custom_roles as restrictive for update to authenticated
  using (
    public.is_super_owner((select auth.uid()))
    or private.has_role((select auth.uid()), tenant_id, 'owner'::public.app_role)
  )
  with check (
    public.is_super_owner((select auth.uid()))
    or private.has_role((select auth.uid()), tenant_id, 'owner'::public.app_role)
  );

drop policy if exists custom_roles_owner_only_delete_guard on public.custom_roles;
create policy custom_roles_owner_only_delete_guard
  on public.custom_roles as restrictive for delete to authenticated
  using (
    public.is_super_owner((select auth.uid()))
    or private.has_role((select auth.uid()), tenant_id, 'owner'::public.app_role)
  );

drop policy if exists role_permissions_owner_only_insert_guard on public.role_permissions;
create policy role_permissions_owner_only_insert_guard
  on public.role_permissions as restrictive for insert to authenticated
  with check (
    public.is_super_owner((select auth.uid()))
    or (tenant_id is not null and private.has_role((select auth.uid()), tenant_id, 'owner'::public.app_role))
  );

drop policy if exists role_permissions_owner_only_update_guard on public.role_permissions;
create policy role_permissions_owner_only_update_guard
  on public.role_permissions as restrictive for update to authenticated
  using (
    public.is_super_owner((select auth.uid()))
    or (tenant_id is not null and private.has_role((select auth.uid()), tenant_id, 'owner'::public.app_role))
  )
  with check (
    public.is_super_owner((select auth.uid()))
    or (tenant_id is not null and private.has_role((select auth.uid()), tenant_id, 'owner'::public.app_role))
  );

drop policy if exists role_permissions_owner_only_delete_guard on public.role_permissions;
create policy role_permissions_owner_only_delete_guard
  on public.role_permissions as restrictive for delete to authenticated
  using (
    public.is_super_owner((select auth.uid()))
    or (tenant_id is not null and private.has_role((select auth.uid()), tenant_id, 'owner'::public.app_role))
  );

commit;

-- SOURCE MIGRATION: 20261112005412_protect_tenant_owner_from_custom_role_demotion.sql
-- Prevent a custom staff role from ever replacing the tenant owner's owner role.
begin;

create or replace function public.assign_custom_role_to_user(
  _user_id uuid, _tenant_id uuid, _custom_role_id uuid, _branch_id uuid, _actor_id uuid
)
returns void
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'private', 'pg_temp'
as $function$
declare
  v_target_role public.app_role;
  v_has_target_role boolean := false;
begin
  if auth.uid() is null or _actor_id is distinct from auth.uid() then
    raise exception 'Authenticated actor mismatch' using errcode = '42501';
  end if;
  if not public.is_super_owner(auth.uid()) and not exists (
    select 1 from public.user_roles actor_role
     where actor_role.user_id = auth.uid() and actor_role.tenant_id = _tenant_id
       and actor_role.role = 'owner'::public.app_role
  ) then
    raise exception 'Only the tenant owner or platform super owner may assign custom roles' using errcode = '42501';
  end if;
  if not public.has_permission(auth.uid(), _tenant_id, 'roles.manage')
     or not public.has_permission(auth.uid(), _tenant_id, 'users.change_role') then
    raise exception 'Permission denied: roles.manage' using errcode = '42501';
  end if;
  if not exists (select 1 from public.custom_roles where id = _custom_role_id and tenant_id = _tenant_id) then
    raise exception 'Custom role does not belong to this tenant' using errcode = '23503';
  end if;

  select ur.role into v_target_role from public.user_roles ur
   where ur.user_id = _user_id and ur.tenant_id = _tenant_id for update;
  v_has_target_role := found;

  if v_has_target_role and v_target_role = 'owner'::public.app_role then
    raise exception 'The tenant owner cannot be assigned a custom staff role' using errcode = '42501';
  end if;
  if not v_has_target_role and not exists (
    select 1 from public.profiles p where p.id = _user_id and p.tenant_id = _tenant_id
  ) then
    raise exception 'Target user does not belong to this tenant' using errcode = 'P0002';
  end if;

  if v_has_target_role and v_target_role = 'manager'::public.app_role
     and not public.is_super_owner(auth.uid())
     and not exists (
       select 1 from public.user_roles actor_role
        where actor_role.user_id = auth.uid() and actor_role.tenant_id = _tenant_id
          and actor_role.role = 'owner'::public.app_role
     ) then
    raise exception 'You cannot change the role of a manager' using errcode = '42501';
  end if;

  if _branch_id is not null and not exists (
    select 1 from public.branches
     where id = _branch_id and tenant_id = _tenant_id and is_active = true
  ) then
    raise exception 'Branch does not belong to the requested tenant or is inactive' using errcode = '23503';
  end if;

  delete from public.user_roles where user_id = _user_id and tenant_id = _tenant_id;
  insert into public.user_roles (user_id, tenant_id, role, branch_id, hired_by, custom_role_id)
  values (_user_id, _tenant_id, 'waiter'::public.app_role, _branch_id, auth.uid(), _custom_role_id);
  update public.profiles set branch_id = _branch_id where id = _user_id and tenant_id = _tenant_id;
end;
$function$;

commit;


-- =====================================================================

-- SOURCE MIGRATION: 20261114141029_fix_atomic_stock_decrement_for_pos_checkout.sql
-- =====================================================================

-- Fix POS checkout stock decrement with the nonnegative inventory constraint.
-- Negative deltas must UPDATE the existing row directly: INSERT ... ON CONFLICT
-- evaluates CHECK constraints on the proposed row before conflict resolution.
CREATE OR REPLACE FUNCTION public.apply_stock_change(
  _tenant_id uuid,
  _product_id uuid,
  _branch_id uuid,
  _delta numeric
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE
  v_rows integer;
BEGIN
  IF _tenant_id IS NULL OR _product_id IS NULL OR _branch_id IS NULL
     OR _delta IS NULL OR _delta = 'NaN'::numeric
     OR abs(_delta) > 999999999 THEN
    RAISE EXCEPTION 'Invalid stock change request' USING ERRCODE = '22023';
  END IF;

  PERFORM 1 FROM public.products
   WHERE id = _product_id AND tenant_id = _tenant_id
   FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Product does not belong to the requested tenant' USING ERRCODE = '23503';
  END IF;

  PERFORM 1 FROM public.branches
   WHERE id = _branch_id AND tenant_id = _tenant_id
   FOR KEY SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Branch does not belong to the requested tenant' USING ERRCODE = '23503';
  END IF;

  IF _delta < 0 THEN
    UPDATE public.inventory
       SET quantity = quantity + _delta,
           updated_at = now()
     WHERE tenant_id = _tenant_id
       AND product_id = _product_id
       AND branch_id = _branch_id
       AND quantity + _delta >= 0;
    GET DIAGNOSTICS v_rows = ROW_COUNT;
    IF v_rows = 0 THEN
      RAISE EXCEPTION 'Insufficient stock or inventory record missing'
        USING ERRCODE = '23514';
    END IF;
    RETURN;
  END IF;

  INSERT INTO public.inventory (tenant_id, product_id, branch_id, quantity, updated_at)
  VALUES (_tenant_id, _product_id, _branch_id, _delta, now())
  ON CONFLICT (product_id, branch_id) DO UPDATE
    SET quantity = public.inventory.quantity + EXCLUDED.quantity,
        updated_at = now()
    WHERE public.inventory.tenant_id = EXCLUDED.tenant_id;
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  IF v_rows = 0 THEN
    RAISE EXCEPTION 'Inventory tenant mismatch' USING ERRCODE = '23514';
  END IF;
END;
$function$;


-- =====================================================================

-- SOURCE MIGRATION: 20261114141500_grant_authenticated_marketing_campaign_reads.sql
-- =====================================================================

-- Campaigns are tenant-filtered by RLS; allow authenticated POS clients to read them.
GRANT SELECT ON TABLE public.marketing_campaigns TO authenticated;


-- =====================================================================

-- SOURCE MIGRATION: 20261115000001_customer_credit_accounts_and_collections.sql
-- =====================================================================

-- Customer credit accounts, per-customer credit ceilings, and append-only collections.
begin;

alter table public.customers
  add column credit_limit numeric(14,2) not null default 0
    check (credit_limit >= 0 and credit_limit <> 'NaN'::numeric);

alter table public.customers
  add constraint customers_id_tenant_unique unique (id, tenant_id);

alter table public.sales
  add column customer_id uuid,
  add constraint sales_customer_id_customer_tenant_unique unique (id, customer_id, tenant_id),
  add constraint sales_customer_tenant_fkey
    foreign key (customer_id, tenant_id)
    references public.customers (id, tenant_id) on delete restrict;

alter type public.payment_method add value if not exists 'credit';

create index sales_customer_account_idx
  on public.sales (tenant_id, customer_id, created_at desc, id desc)
  where customer_id is not null;

create table public.customer_payments (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete restrict,
  branch_id uuid not null,
  customer_id uuid not null,
  sale_id uuid not null,
  amount numeric(14,2) not null check (amount > 0 and amount <> 'NaN'::numeric),
  method public.payment_method not null check (method in ('cash','card','transfer')),
  cash_session_id uuid,
  reference text,
  notes text,
  idempotency_key uuid not null,
  created_by uuid not null default auth.uid() references auth.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  constraint customer_payments_branch_tenant_fkey
    foreign key (branch_id, tenant_id) references public.branches(id, tenant_id) on delete restrict,
  constraint customer_payments_customer_tenant_fkey
    foreign key (customer_id, tenant_id) references public.customers(id, tenant_id) on delete restrict,
  constraint customer_payments_sale_customer_fkey
    foreign key (sale_id, customer_id, tenant_id)
    references public.sales(id, customer_id, tenant_id) on delete restrict,
  constraint customer_payments_session_scope_fkey
    foreign key (cash_session_id, tenant_id, branch_id)
    references public.cash_sessions(id, tenant_id, branch_id) on delete restrict,
  constraint customer_payments_cash_session_rule
    check ((method = 'cash' and cash_session_id is not null) or (method <> 'cash' and cash_session_id is null)),
  constraint customer_payments_reference_length check (reference is null or length(reference) <= 120),
  constraint customer_payments_notes_length check (notes is null or length(notes) <= 1000),
  constraint customer_payments_idempotency_unique unique (tenant_id, idempotency_key)
);

create index customer_payments_customer_date_idx
  on public.customer_payments (tenant_id, customer_id, created_at desc, id desc);
create index customer_payments_sale_idx
  on public.customer_payments (sale_id, tenant_id);
create index customer_payments_session_idx
  on public.customer_payments (cash_session_id)
  where cash_session_id is not null;

alter table public.customer_payments enable row level security;
create policy customer_payments_select
  on public.customer_payments for select to authenticated
  using (
    public.has_permission((select auth.uid()), tenant_id, 'customers.view')
    and private.can_access_branch((select auth.uid()), tenant_id, branch_id)
  );

revoke all on table public.customer_payments from anon, authenticated;
grant select on table public.customer_payments to authenticated;

create or replace function public.record_customer_payment(
  _tenant_id uuid,
  _sale_id uuid,
  _amount numeric,
  _method public.payment_method,
  _cash_session_id uuid,
  _reference text,
  _notes text,
  _idempotency_key uuid
) returns public.customer_payments
language plpgsql
security definer
set search_path = pg_catalog, public, private, pg_temp
as $function$
declare
  v_sale public.sales%rowtype;
  v_customer public.customers%rowtype;
  v_existing public.customer_payments%rowtype;
  v_paid numeric(14,2);
  v_due numeric(14,2);
  v_session public.cash_sessions%rowtype;
  v_result public.customer_payments%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required' using errcode='42501'; end if;
  if _amount is null or _amount <= 0 or _amount = 'NaN'::numeric
     or _idempotency_key is null or _method not in ('cash','card','transfer') then
    raise exception 'Invalid customer payment data' using errcode='22023';
  end if;
  if not public.has_permission(auth.uid(), _tenant_id, 'customers.manage') then
    raise exception 'Permission denied: customers.manage' using errcode='42501';
  end if;

  select * into v_existing from public.customer_payments
   where tenant_id=_tenant_id and idempotency_key=_idempotency_key;
  if found then return v_existing; end if;

  select * into v_sale from public.sales
   where id=_sale_id and tenant_id=_tenant_id for update;
  if not found or v_sale.customer_id is null or v_sale.status <> 'completed' then
    raise exception 'Customer invoice not found or not collectible' using errcode='P0002';
  end if;
  if not private.can_access_branch(auth.uid(), _tenant_id, v_sale.branch_id) then
    raise exception 'Branch access denied' using errcode='42501';
  end if;
  select * into v_customer from public.customers
   where id=v_sale.customer_id and tenant_id=_tenant_id for update;
  if not found then raise exception 'Customer not found' using errcode='P0002'; end if;

  select coalesce(sum(p.amount),0) into v_paid from public.payments p
   where p.sale_id=_sale_id and p.tenant_id=_tenant_id;
  select v_paid + coalesce(sum(cp.amount),0) into v_paid
   from public.customer_payments cp where cp.sale_id=_sale_id and cp.tenant_id=_tenant_id;
  select coalesce(sum(r.total),0) into v_due from public.sale_refunds r
   where r.sale_id=_sale_id and r.tenant_id=_tenant_id;
  v_due := greatest(round(v_sale.total - v_paid - v_due,2),0);
  if _amount > v_due then raise exception 'Payment exceeds outstanding invoice balance' using errcode='22023'; end if;

  if _method='cash' then
    if _cash_session_id is null then raise exception 'Cash collection requires an open cashier session' using errcode='22023'; end if;
    select * into v_session from public.cash_sessions
     where id=_cash_session_id and tenant_id=_tenant_id and branch_id=v_sale.branch_id
     for update;
    if not found or v_session.status <> 'open' then
      raise exception 'Cash session is not open for this branch' using errcode='55000';
    end if;
    if v_session.cashier_id <> auth.uid()
       and not private.is_tenant_admin(auth.uid(),_tenant_id)
       and not public.is_super_owner(auth.uid()) then
      raise exception 'Cannot use another cashier session' using errcode='42501';
    end if;
  elsif _cash_session_id is not null then
    raise exception 'Only cash collections can use a cash session' using errcode='22023';
  end if;

  insert into public.customer_payments(
    tenant_id,branch_id,customer_id,sale_id,amount,method,cash_session_id,
    reference,notes,idempotency_key,created_by
  ) values (
    _tenant_id,v_sale.branch_id,v_sale.customer_id,_sale_id,_amount,_method,
    _cash_session_id,nullif(btrim(_reference),''),nullif(btrim(_notes),''),
    _idempotency_key,auth.uid()
  ) returning * into v_result;
  return v_result;
end;
$function$;

revoke all on function public.record_customer_payment(uuid,uuid,numeric,public.payment_method,uuid,text,text,uuid) from public, anon;
grant execute on function public.record_customer_payment(uuid,uuid,numeric,public.payment_method,uuid,text,text,uuid) to authenticated, service_role;

-- A single customer-facing account view: prior payments + new collections + refunds.
create or replace view public.customer_account_balances
with (security_invoker = true) as
select
  s.tenant_id,
  s.customer_id,
  count(*) filter (where s.status='completed')::bigint as invoice_count,
  coalesce(sum(s.total) filter (where s.status='completed'),0)::numeric(14,2) as invoiced_total,
  coalesce(sum(coalesce(p.paid,0) + coalesce(cp.collected,0)),0)::numeric(14,2) as paid_total,
  coalesce(sum(coalesce(r.refunded,0)),0)::numeric(14,2) as refunded_total,
  greatest(
    coalesce(sum(s.total - coalesce(p.paid,0) - coalesce(cp.collected,0) - coalesce(r.refunded,0))
      filter (where s.status='completed'),0),0
  )::numeric(14,2) as outstanding_balance
from public.sales s
left join lateral (
  select sum(amount) paid from public.payments where sale_id=s.id and tenant_id=s.tenant_id
) p on true
left join lateral (
  select sum(amount) collected from public.customer_payments where sale_id=s.id and tenant_id=s.tenant_id
) cp on true
left join lateral (
  select sum(total) refunded from public.sale_refunds where sale_id=s.id and tenant_id=s.tenant_id
) r on true
where s.customer_id is not null
group by s.tenant_id,s.customer_id;

grant select on public.customer_account_balances to authenticated;

commit;



-- =====================================================================

-- SOURCE MIGRATION: 20261115000002_customer_credit_sale_rpc.sql
-- =====================================================================

begin;

create or replace function public.create_sale_with_customer(
  _tenant_id uuid,
  _branch_id uuid,
  _cashier_id uuid,
  _session_id uuid,
  _discount numeric,
  _customer_id uuid,
  _paid_amount numeric,
  _paid_method public.payment_method,
  _items jsonb
) returns public.sales
language plpgsql
security definer
set search_path = pg_catalog, public, private, pg_temp
as $function$
declare
  v_tax_rate numeric(5,2);
  v_subtotal numeric(12,2) := 0;
  v_discount numeric(12,2);
  v_taxable numeric(12,2);
  v_tax_amount numeric(12,2);
  v_total numeric(12,2);
  v_paid numeric(12,2);
  v_new_debt numeric(12,2);
  v_existing_debt numeric(14,2);
  v_customer public.customers%rowtype;
  v_item jsonb;
  v_product public.products%rowtype;
  v_product_id uuid;
  v_quantity numeric(12,3);
  v_sale public.sales%rowtype;
begin
  if auth.uid() is null or auth.uid() <> _cashier_id then
    raise exception 'Authenticated cashier identity mismatch' using errcode='42501';
  end if;
  if not public.has_permission(auth.uid(),_tenant_id,'pos.create_sale') then
    raise exception 'Permission denied: pos.create_sale' using errcode='42501';
  end if;
  if not private.can_access_branch(auth.uid(),_tenant_id,_branch_id) then
    raise exception 'You cannot create sales in this branch' using errcode='42501';
  end if;
  if not exists (
    select 1 from public.cash_sessions cs
     where cs.id=_session_id and cs.tenant_id=_tenant_id
       and cs.branch_id=_branch_id and cs.cashier_id=_cashier_id and cs.status='open'
     for update
  ) then
    raise exception 'An open cashier session for this branch is required' using errcode='55000';
  end if;
  if jsonb_typeof(_items)<>'array' or jsonb_array_length(_items)=0 or jsonb_array_length(_items)>300 then
    raise exception 'Sale must contain between 1 and 300 items' using errcode='22023';
  end if;
  if _paid_amount is null or _paid_amount<0 or _paid_amount='NaN'::numeric
     or _paid_method not in ('cash','card','transfer') then
    raise exception 'Invalid initial payment' using errcode='22023';
  end if;

  if _customer_id is not null then
    select * into v_customer from public.customers
     where id=_customer_id and tenant_id=_tenant_id and is_active=true
     for update;
    if not found then raise exception 'Customer is unavailable or belongs to another tenant' using errcode='23503'; end if;
  end if;

  select tax_rate into v_tax_rate from public.tenants where id=_tenant_id;
  if not found then raise exception 'Tenant not found' using errcode='P0002'; end if;

  for v_item in
    select value from jsonb_array_elements(_items) order by (value->>'product_id')::uuid
  loop
    v_product_id := (v_item->>'product_id')::uuid;
    v_quantity := (v_item->>'quantity')::numeric;
    if v_quantity is null or v_quantity<=0 or v_quantity>999999.999 then
      raise exception 'Invalid item quantity' using errcode='22023';
    end if;
    select * into v_product from public.products
     where id=v_product_id and tenant_id=_tenant_id and is_active=true for update;
    if not found then raise exception 'Product is unavailable or belongs to another tenant' using errcode='23503'; end if;
    v_subtotal := v_subtotal + round(v_product.sale_price*v_quantity,2);
  end loop;

  v_discount := coalesce(_discount,0);
  if v_discount<0 or v_discount>v_subtotal then raise exception 'Discount must be between zero and subtotal' using errcode='22023'; end if;
  v_taxable := greatest(v_subtotal-v_discount,0);
  v_tax_amount := round(v_taxable*(v_tax_rate/100),2);
  v_total := round(v_taxable+v_tax_amount,2);
  if _paid_amount>v_total then raise exception 'Initial payment exceeds invoice total' using errcode='22023'; end if;
  if _customer_id is null and _paid_amount<>v_total then
    raise exception 'Select a customer for credit or partial payment' using errcode='22023';
  end if;

  v_paid := round(_paid_amount,2);
  v_new_debt := greatest(v_total-v_paid,0);
  if _customer_id is not null and v_new_debt>0 then
    select coalesce(sum(
      greatest(s.total
        - coalesce((select sum(p.amount) from public.payments p where p.sale_id=s.id and p.tenant_id=s.tenant_id),0)
        - coalesce((select sum(cp.amount) from public.customer_payments cp where cp.sale_id=s.id and cp.tenant_id=s.tenant_id),0)
        - coalesce((select sum(r.total) from public.sale_refunds r where r.sale_id=s.id and r.tenant_id=s.tenant_id),0),0)
    ),0)
    into v_existing_debt
    from public.sales s
    where s.tenant_id=_tenant_id and s.customer_id=_customer_id and s.status='completed';

    if v_existing_debt+v_new_debt>v_customer.credit_limit then
      raise exception 'Customer credit limit exceeded. Available credit: %',
        greatest(v_customer.credit_limit-v_existing_debt,0) using errcode='22023';
    end if;
  end if;

  insert into public.sales(
    tenant_id,branch_id,cashier_id,session_id,invoice_no,
    subtotal,discount,tax_amount,total,payment_method,customer_id
  ) values (
    _tenant_id,_branch_id,_cashier_id,_session_id,0,
    v_subtotal,v_discount,v_tax_amount,v_total,
    case when v_paid=v_total then _paid_method when v_paid=0 then 'credit'::public.payment_method else 'mixed'::public.payment_method end,
    _customer_id
  ) returning * into v_sale;

  for v_item in
    select value from jsonb_array_elements(_items) order by (value->>'product_id')::uuid
  loop
    v_product_id := (v_item->>'product_id')::uuid;
    v_quantity := (v_item->>'quantity')::numeric;
    select * into v_product from public.products
     where id=v_product_id and tenant_id=_tenant_id and is_active=true for update;
    if not found then raise exception 'Product became unavailable during checkout' using errcode='23503'; end if;
    insert into public.sale_items(tenant_id,sale_id,product_id,product_name,quantity,unit_price,tax_rate,line_total)
    values(_tenant_id,v_sale.id,v_product.id,v_product.name,v_quantity,v_product.sale_price,v_tax_rate,
      round(v_product.sale_price*v_quantity,2));
  end loop;

  if v_paid>0 then
    insert into public.payments(tenant_id,sale_id,method,amount)
    values(_tenant_id,v_sale.id,_paid_method,v_paid);
  end if;
  return v_sale;
end;
$function$;

revoke all on function public.create_sale_with_customer(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb) from public,anon;
grant execute on function public.create_sale_with_customer(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb) to authenticated,service_role;

commit;



-- =====================================================================

-- SOURCE MIGRATION: 20261115000003_customer_cash_collection_reconciliation.sql
-- =====================================================================

-- Include cash collections from customer receivables in the cashier's expected drawer balance.
begin;
create or replace function public.close_cash_session(_session_id uuid, _closing_balance numeric)
returns public.cash_sessions
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'private', 'pg_temp'
as $function$
declare
  v_session public.cash_sessions%rowtype;
  v_expected numeric(12,2);
begin
  if auth.uid() is null then raise exception 'Authentication required' using errcode = '42501'; end if;
  if _closing_balance is null or _closing_balance < 0 or _closing_balance = 'NaN'::numeric then
    raise exception 'Closing balance must be zero or greater' using errcode = '22023';
  end if;
  select * into v_session from public.cash_sessions where id = _session_id for update;
  if not found then raise exception 'Cash session not found' using errcode = 'P0002'; end if;
  if not public.has_permission(auth.uid(), v_session.tenant_id, 'cash.close') then
    raise exception 'Permission denied: cash.close' using errcode = '42501';
  end if;
  if v_session.status <> 'open' then raise exception 'Cash session is already closed' using errcode = '55000'; end if;
  if auth.uid() <> v_session.cashier_id and not private.is_tenant_admin(auth.uid(), v_session.tenant_id) then
    raise exception 'You cannot close this cashier session' using errcode = '42501';
  end if;
  select round(
      v_session.opening_balance
      + coalesce((select sum(p.amount) from public.payments p
        join public.sales s on s.id = p.sale_id
        where s.session_id = v_session.id and s.tenant_id = v_session.tenant_id
          and s.status in ('completed','refunded') and p.method = 'cash'), 0)
      - coalesce((select sum(r.total) from public.sale_refunds r
        where r.cash_session_id = v_session.id and r.tenant_id = v_session.tenant_id
          and r.refund_method = 'cash'), 0)
      - coalesce((select sum(sp.amount) from public.supplier_payments sp
        where sp.cash_session_id = v_session.id and sp.tenant_id = v_session.tenant_id
          and sp.branch_id = v_session.branch_id and sp.payment_method = 'cash'), 0)
      - coalesce((select sum(cp.amount) from public.customer_payments cp
        where cp.cash_session_id = v_session.id and cp.tenant_id = v_session.tenant_id
          and cp.branch_id = v_session.branch_id and cp.method = 'cash'), 0),
      2
    ) into v_expected;
  update public.cash_sessions
     set status = 'closed',
         closing_balance = _closing_balance,
         expected_cash = v_expected,
         cash_difference = round(_closing_balance - v_expected, 2),
         closed_at = now(),
         updated_at = now()
   where id = v_session.id
   returning * into v_session;
  return v_session;
end;
$function$;
revoke all on function public.close_cash_session(uuid, numeric) from public, anon;
grant execute on function public.close_cash_session(uuid, numeric) to authenticated, service_role;
commit;



-- =====================================================================

-- SOURCE MIGRATION: 20261115000004_fix_customer_balance_aggregation.sql
-- =====================================================================

begin;
create or replace view public.customer_account_balances
with (security_invoker = true) as
select s.tenant_id,s.customer_id,
 count(*) filter (where s.status='completed')::bigint as invoice_count,
 coalesce(sum(s.total) filter (where s.status='completed'),0)::numeric(14,2) as invoiced_total,
 coalesce(sum(coalesce(p.paid,0)+coalesce(cp.collected,0)) filter (where s.status='completed'),0)::numeric(14,2) as paid_total,
 coalesce(sum(coalesce(r.refunded,0)) filter (where s.status='completed'),0)::numeric(14,2) as refunded_total,
 coalesce(sum(greatest(s.total-coalesce(p.paid,0)-coalesce(cp.collected,0)-coalesce(r.refunded,0),0)) filter (where s.status='completed'),0)::numeric(14,2) as outstanding_balance
from public.sales s
left join lateral (select sum(amount) paid from public.payments where sale_id=s.id and tenant_id=s.tenant_id) p on true
left join lateral (select sum(amount) collected from public.customer_payments where sale_id=s.id and tenant_id=s.tenant_id) cp on true
left join lateral (select sum(total) refunded from public.sale_refunds where sale_id=s.id and tenant_id=s.tenant_id) r on true
where s.customer_id is not null
group by s.tenant_id,s.customer_id;
grant select on public.customer_account_balances to authenticated;
commit;


-- =====================================================================

-- SOURCE MIGRATION: 20261115000005_company_branch_creator_isolation.sql
-- =====================================================================

-- Company and creator isolation for branch-scoped restaurant data.
-- Additive and backward-compatible: legacy rows are preserved; ambiguous legacy branches remain unassigned.
begin;

alter table public.branches
  add column if not exists company_id uuid;
do $$ begin
  if not exists (select 1 from pg_constraint where conname='branches_company_id_fkey' and conrelid='public.branches'::regclass) then
    alter table public.branches add constraint branches_company_id_fkey
      foreign key (company_id) references public.companies(id) on delete restrict;
  end if;
end $$;

alter table public.customers add column if not exists created_by uuid references auth.users(id) on delete set null;
alter table public.suppliers add column if not exists created_by uuid references auth.users(id) on delete set null;
alter table public.products add column if not exists created_by uuid references auth.users(id) on delete set null;

-- Backfill only when a tenant has exactly one company; never guess across multiple companies.
update public.branches b
set company_id = x.company_id
from (
  select tenant_id, min(id::text)::uuid as company_id
  from public.companies
  group by tenant_id
  having count(*) = 1
) x
where b.tenant_id = x.tenant_id and b.company_id is null;

create index if not exists branches_tenant_company_idx on public.branches(tenant_id, company_id);
create index if not exists customers_tenant_creator_idx on public.customers(tenant_id, created_by);
create index if not exists suppliers_tenant_creator_idx on public.suppliers(tenant_id, created_by);
create index if not exists products_tenant_creator_idx on public.products(tenant_id, created_by);

create or replace function private.assign_creator_and_validate_branch_company()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, private, pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_company uuid;
  v_company_count integer;
  v_is_super boolean;
begin
  v_is_super := exists (select 1 from public.super_owners so where so.user_id = v_uid);

  if tg_table_name in ('customers','suppliers','products') then
    if tg_op = 'INSERT' then
      if new.created_by is null then new.created_by := v_uid; end if;
      if not v_is_super and new.created_by is distinct from v_uid then
        raise exception 'Creator must be the authenticated user' using errcode='42501';
      end if;
    elsif new.created_by is distinct from old.created_by and not v_is_super then
      raise exception 'Record creator is immutable' using errcode='42501';
    end if;
    return new;
  end if;

  if tg_table_name = 'branches' then
    if new.company_id is null then
      select count(distinct ur.company_id), min(ur.company_id::text)::uuid
        into v_company_count, v_company
      from public.user_roles ur
      where ur.user_id = v_uid and ur.tenant_id = new.tenant_id and ur.company_id is not null;
      if v_company_count = 1 then
        new.company_id := v_company;
      else
        select count(*), min(c.id::text)::uuid
          into v_company_count, v_company
        from public.companies c where c.tenant_id = new.tenant_id;
        if v_company_count = 1 then new.company_id := v_company; end if;
      end if;
    end if;

    if new.company_id is null and exists (
      select 1 from public.companies c where c.tenant_id = new.tenant_id
    ) then
      raise exception 'Select the company that owns this branch' using errcode='23502';
    end if;

    if new.company_id is not null and not exists (
      select 1 from public.companies c
      where c.id = new.company_id and c.tenant_id = new.tenant_id
    ) then
      raise exception 'Branch company must belong to the same tenant' using errcode='23514';
    end if;

    if not v_is_super and new.company_id is not null and not exists (
      select 1 from public.user_roles ur
      where ur.user_id = v_uid and ur.tenant_id = new.tenant_id
        and ur.company_id = new.company_id and ur.role in ('owner','manager')
    ) then
      raise exception 'You cannot create or move a branch outside your company' using errcode='42501';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists customers_assign_creator on public.customers;
create trigger customers_assign_creator before insert or update of created_by on public.customers
for each row execute function private.assign_creator_and_validate_branch_company();
drop trigger if exists suppliers_assign_creator on public.suppliers;
create trigger suppliers_assign_creator before insert or update of created_by on public.suppliers
for each row execute function private.assign_creator_and_validate_branch_company();
drop trigger if exists products_assign_creator on public.products;
create trigger products_assign_creator before insert or update of created_by on public.products
for each row execute function private.assign_creator_and_validate_branch_company();
drop trigger if exists branches_validate_company on public.branches;
create trigger branches_validate_company before insert or update of company_id, tenant_id on public.branches
for each row execute function private.assign_creator_and_validate_branch_company();

-- Branch authorization is tenant + company aware. The platform owner remains global.
create or replace function private.can_access_branch(_user_id uuid, _tenant_id uuid, _branch_id uuid)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, private, pg_temp
as $$
  select
    exists (select 1 from public.super_owners so where so.user_id = _user_id)
    or exists (
      select 1
      from public.user_roles ur
      join public.branches b on b.id = _branch_id and b.tenant_id = _tenant_id
      where ur.user_id = _user_id
        and ur.tenant_id = _tenant_id
        and (
          (ur.role in ('owner','manager','accountant')
            and (
              (ur.company_id is not null and b.company_id = ur.company_id)
              or (ur.company_id is null and b.company_id is null)
            ))
          or (ur.branch_id = _branch_id
              and (ur.company_id is null or b.company_id = ur.company_id))
        )
    );
$$;

-- Restrictive creator gates prevent permissive tenant-wide policies from exposing another manager's master records.
do $$
declare t text;
begin
  foreach t in array array['customers','suppliers','products'] loop
    execute format('drop policy if exists creator_scope_%I on public.%I', t, t);
    execute format(
      'create policy creator_scope_%I on public.%I as restrictive for select to authenticated using (
        created_by = (select auth.uid())
        or exists (select 1 from public.super_owners so where so.user_id = (select auth.uid()))
        or created_by is null
      )', t, t
    );
    execute format(
      'create policy creator_update_%I on public.%I as restrictive for update to authenticated using (
        created_by = (select auth.uid())
        or exists (select 1 from public.super_owners so where so.user_id = (select auth.uid()))
      ) with check (
        created_by = (select auth.uid())
        or exists (select 1 from public.super_owners so where so.user_id = (select auth.uid()))
      )', t, t
    );
    execute format(
      'create policy creator_delete_%I on public.%I as restrictive for delete to authenticated using (
        created_by = (select auth.uid())
        or exists (select 1 from public.super_owners so where so.user_id = (select auth.uid()))
      )', t, t
    );
    execute format(
      'create policy creator_insert_%I on public.%I as restrictive for insert to authenticated with check (
        created_by = (select auth.uid())
        or exists (select 1 from public.super_owners so where so.user_id = (select auth.uid()))
      )', t, t
    );
  end loop;
end $$;

commit;


-- =====================================================================

-- SOURCE MIGRATION: 20261115000006_enforce_company_branch_rls.sql
-- =====================================================================

-- Complete company boundary enforcement for companies and branches.
begin;

-- Existing manager profiles already carry an authoritative company_id.
-- Copy it to their role memberships and to branches they explicitly manage.
alter table public.branches disable trigger branches_validate_company;
update public.branches b
set company_id=p.company_id
from public.profiles p
where p.id=b.manager_id and p.tenant_id=b.tenant_id
  and p.company_id is not null and b.company_id is null;
alter table public.branches enable trigger branches_validate_company;

update public.user_roles ur
set company_id=p.company_id
from public.profiles p
where p.id=ur.user_id and p.tenant_id=ur.tenant_id
  and p.company_id is not null and ur.company_id is null;

-- Branch visibility and mutation are restricted to the assigned company.
drop policy if exists company_scope_branches_select on public.branches;
create policy company_scope_branches_select on public.branches
as restrictive for select to authenticated
using (private.can_access_branch((select auth.uid()),tenant_id,id));

drop policy if exists company_scope_branches_insert on public.branches;
create policy company_scope_branches_insert on public.branches
as restrictive for insert to authenticated
with check (
  exists(select 1 from public.super_owners so where so.user_id=(select auth.uid()))
  or exists(select 1 from public.user_roles ur where ur.user_id=(select auth.uid())
    and ur.tenant_id=branches.tenant_id and ur.company_id=branches.company_id
    and ur.role in ('owner','manager'))
);

drop policy if exists company_scope_branches_update on public.branches;
create policy company_scope_branches_update on public.branches
as restrictive for update to authenticated
using (private.can_access_branch((select auth.uid()),tenant_id,id))
with check (
  exists(select 1 from public.super_owners so where so.user_id=(select auth.uid()))
  or exists(select 1 from public.user_roles ur where ur.user_id=(select auth.uid())
    and ur.tenant_id=branches.tenant_id and ur.company_id=branches.company_id
    and ur.role in ('owner','manager'))
);

drop policy if exists company_scope_branches_delete on public.branches;
create policy company_scope_branches_delete on public.branches
as restrictive for delete to authenticated
using (private.can_access_branch((select auth.uid()),tenant_id,id));

-- Company records are visible only to their assigned company members and the platform owner.
drop policy if exists company_scope_companies_select on public.companies;
create policy company_scope_companies_select on public.companies
as restrictive for select to authenticated
using (
  exists(select 1 from public.super_owners so where so.user_id=(select auth.uid()))
  or exists(select 1 from public.user_roles ur where ur.user_id=(select auth.uid())
    and ur.tenant_id=companies.tenant_id
    and (ur.company_id=companies.id or (ur.company_id is null and ur.role='owner')))
);

drop policy if exists company_scope_companies_insert on public.companies;
create policy company_scope_companies_insert on public.companies
as restrictive for insert to authenticated
with check (
  exists(select 1 from public.super_owners so where so.user_id=(select auth.uid()))
  or exists(select 1 from public.user_roles ur where ur.user_id=(select auth.uid())
    and ur.tenant_id=companies.tenant_id and ur.company_id is null and ur.role='owner')
);

drop policy if exists company_scope_companies_update on public.companies;
create policy company_scope_companies_update on public.companies
as restrictive for update to authenticated
using (
  exists(select 1 from public.super_owners so where so.user_id=(select auth.uid()))
  or exists(select 1 from public.user_roles ur where ur.user_id=(select auth.uid())
    and ur.tenant_id=companies.tenant_id
    and (ur.company_id=companies.id or (ur.company_id is null and ur.role='owner')))
)
with check (
  exists(select 1 from public.super_owners so where so.user_id=(select auth.uid()))
  or exists(select 1 from public.user_roles ur where ur.user_id=(select auth.uid())
    and ur.tenant_id=companies.tenant_id
    and (ur.company_id=companies.id or (ur.company_id is null and ur.role='owner')))
);

drop policy if exists company_scope_companies_delete on public.companies;
create policy company_scope_companies_delete on public.companies
as restrictive for delete to authenticated
using (
  exists(select 1 from public.super_owners so where so.user_id=(select auth.uid()))
  or exists(select 1 from public.user_roles ur where ur.user_id=(select auth.uid())
    and ur.tenant_id=companies.tenant_id
    and (ur.company_id=companies.id or (ur.company_id is null and ur.role='owner')))
);

commit;


-- =====================================================================

-- SOURCE MIGRATION: 20261115000007_scope_cash_sessions_to_company.sql
-- =====================================================================

-- Close cash-session mutation paths across company boundaries.
begin;
drop policy if exists company_scope_cash_sessions_insert on public.cash_sessions;
create policy company_scope_cash_sessions_insert on public.cash_sessions as restrictive for insert to authenticated
with check (private.can_access_branch((select auth.uid()),tenant_id,branch_id) and cashier_id=(select auth.uid()));
drop policy if exists company_scope_cash_sessions_update on public.cash_sessions;
create policy company_scope_cash_sessions_update on public.cash_sessions as restrictive for update to authenticated
using (private.can_access_branch((select auth.uid()),tenant_id,branch_id) and (cashier_id=(select auth.uid()) or exists(select 1 from public.super_owners so where so.user_id=(select auth.uid())) or exists(select 1 from public.user_roles ur where ur.user_id=(select auth.uid()) and ur.tenant_id=cash_sessions.tenant_id and ur.company_id=(select b.company_id from public.branches b where b.id=cash_sessions.branch_id) and ur.role in ('owner','manager'))))
with check (private.can_access_branch((select auth.uid()),tenant_id,branch_id) and (cashier_id=(select auth.uid()) or exists(select 1 from public.super_owners so where so.user_id=(select auth.uid())) or exists(select 1 from public.user_roles ur where ur.user_id=(select auth.uid()) and ur.tenant_id=cash_sessions.tenant_id and ur.company_id=(select b.company_id from public.branches b where b.id=cash_sessions.branch_id) and ur.role in ('owner','manager'))));
drop policy if exists company_scope_cash_sessions_delete on public.cash_sessions;
create policy company_scope_cash_sessions_delete on public.cash_sessions as restrictive for delete to authenticated
using (private.can_access_branch((select auth.uid()),tenant_id,branch_id) and (exists(select 1 from public.super_owners so where so.user_id=(select auth.uid())) or exists(select 1 from public.user_roles ur where ur.user_id=(select auth.uid()) and ur.tenant_id=cash_sessions.tenant_id and ur.company_id=(select b.company_id from public.branches b where b.id=cash_sessions.branch_id) and ur.role in ('owner','manager'))));
commit;


-- =====================================================================

-- SOURCE MIGRATION: 20261118000001_allow_company_members_to_read_assigned_company.sql
-- =====================================================================

-- Allow a company manager to read only the company assigned to their membership.
-- Super owners retain global visibility; unassigned tenant owners retain tenant company visibility.
begin;

drop policy if exists permission_gate_companies_select on public.companies;
create policy permission_gate_companies_select on public.companies
as restrictive for select to authenticated
using (
  public.is_super_owner((select auth.uid()))
  or has_permission((select auth.uid()), tenant_id, 'companies.view')
  or exists (
    select 1
    from public.user_roles ur
    where ur.user_id = (select auth.uid())
      and ur.tenant_id = companies.tenant_id
      and ur.company_id = companies.id
      and ur.role in ('owner', 'manager')
  )
  or exists (
    select 1
    from public.user_roles ur
    where ur.user_id = (select auth.uid())
      and ur.tenant_id = companies.tenant_id
      and ur.company_id is null
      and ur.role = 'owner'
  )
);

commit;


-- =====================================================================

-- SOURCE MIGRATION: 20261118000002_company_creator_visibility_for_master_data.sql
-- =====================================================================

-- Let company managers see and maintain master records created by coworkers in the same company.
-- Resolve staff company membership from their explicitly assigned branch when the profile lacks company_id.
begin;

update public.profiles p
set company_id = b.company_id
from public.branches b
where b.id = p.branch_id
  and b.tenant_id = p.tenant_id
  and b.company_id is not null
  and p.company_id is null;

update public.user_roles ur
set company_id = p.company_id
from public.profiles p
where p.id = ur.user_id
  and p.tenant_id = ur.tenant_id
  and p.company_id is not null
  and ur.company_id is null;

create index if not exists user_roles_company_member_idx
  on public.user_roles (tenant_id, company_id, user_id)
  where company_id is not null;

create or replace function private.can_access_creator_company(
  _tenant_id uuid,
  _creator_id uuid
)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, private, pg_temp
as $$
  select
    (select auth.uid()) is not null
    and _creator_id is not null
    and exists (
      select 1
      from public.user_roles viewer
      join public.user_roles creator
        on creator.tenant_id = viewer.tenant_id
       and creator.company_id = viewer.company_id
      where viewer.user_id = (select auth.uid())
        and viewer.tenant_id = _tenant_id
        and viewer.company_id is not null
        and creator.user_id = _creator_id
    );
$$;

revoke all on function private.can_access_creator_company(uuid, uuid) from public, anon;
grant execute on function private.can_access_creator_company(uuid, uuid) to authenticated, service_role;

do $$
declare
  t text;
begin
  foreach t in array array['customers', 'suppliers', 'products'] loop
    execute format('drop policy if exists creator_scope_%I on public.%I', t, t);
    execute format(
      'create policy creator_scope_%I on public.%I as restrictive for select to authenticated using (
        created_by = (select auth.uid())
        or created_by is null
        or exists (select 1 from public.super_owners so where so.user_id = (select auth.uid()))
        or private.can_access_creator_company(tenant_id, created_by)
      )',
      t, t
    );

    execute format('drop policy if exists creator_update_%I on public.%I', t, t);
    execute format(
      'create policy creator_update_%I on public.%I as restrictive for update to authenticated using (
        created_by = (select auth.uid())
        or exists (select 1 from public.super_owners so where so.user_id = (select auth.uid()))
        or private.can_access_creator_company(tenant_id, created_by)
      ) with check (
        created_by = (select auth.uid())
        or exists (select 1 from public.super_owners so where so.user_id = (select auth.uid()))
        or private.can_access_creator_company(tenant_id, created_by)
      )',
      t, t
    );

    execute format('drop policy if exists creator_delete_%I on public.%I', t, t);
    execute format(
      'create policy creator_delete_%I on public.%I as restrictive for delete to authenticated using (
        created_by = (select auth.uid())
        or exists (select 1 from public.super_owners so where so.user_id = (select auth.uid()))
        or private.can_access_creator_company(tenant_id, created_by)
      )',
      t, t
    );
  end loop;
end $$;

commit;


-- =====================================================================

-- SOURCE MIGRATION: 20261118000003_enforce_company_scope_across_operational_data.sql
-- =====================================================================

-- Enforce company boundaries across operational, HR, finance, and audit data.
-- Every branch-bound row must belong to a branch the signed-in user can access.
begin;

create or replace function private.is_company_member(_tenant_id uuid, _company_id uuid)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, private, pg_temp
as $$
  select (select auth.uid()) is not null
    and _company_id is not null
    and exists (
      select 1 from public.user_roles ur
      where ur.user_id = (select auth.uid())
        and ur.tenant_id = _tenant_id
        and ur.company_id = _company_id
    );
$$;

create or replace function private.can_access_employee_record(_tenant_id uuid, _employee_id uuid)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, private, pg_temp
as $$
  select (select auth.uid()) is not null
    and exists (
      select 1
      from public.employees e
      where e.id = _employee_id
        and e.tenant_id = _tenant_id
        and (
          e.user_id = (select auth.uid())
          or public.is_super_owner((select auth.uid()))
          or (e.branch_id is not null and private.can_access_branch((select auth.uid()), e.tenant_id, e.branch_id))
          or (e.branch_id is null and private.can_access_creator_company(e.tenant_id, e.created_by))
        )
    );
$$;

create or replace function private.can_access_payroll_run_record(_tenant_id uuid, _run_id uuid)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, private, pg_temp
as $$
  select (select auth.uid()) is not null
    and exists (
      select 1
      from public.payroll_runs pr
      where pr.id = _run_id
        and pr.tenant_id = _tenant_id
        and (
          public.is_super_owner((select auth.uid()))
          or (pr.branch_id is not null and private.can_access_branch((select auth.uid()), pr.tenant_id, pr.branch_id))
          or (pr.branch_id is null and private.can_access_creator_company(pr.tenant_id, pr.created_by))
        )
    );
$$;

create or replace function private.can_access_sale_record(_tenant_id uuid, _sale_id uuid)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, private, pg_temp
as $$
  select (select auth.uid()) is not null
    and exists (
      select 1 from public.sales s
      where s.id = _sale_id and s.tenant_id = _tenant_id
        and private.can_access_branch((select auth.uid()), s.tenant_id, s.branch_id)
    );
$$;

create or replace function private.can_access_purchase_record(_tenant_id uuid, _purchase_id uuid)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, private, pg_temp
as $$
  select (select auth.uid()) is not null
    and exists (
      select 1 from public.purchases p
      where p.id = _purchase_id and p.tenant_id = _tenant_id
        and private.can_access_branch((select auth.uid()), p.tenant_id, p.branch_id)
    );
$$;

create or replace function private.can_access_purchase_return_record(_tenant_id uuid, _return_id uuid)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, private, pg_temp
as $$
  select (select auth.uid()) is not null
    and exists (
      select 1 from public.purchase_returns pr
      where pr.id = _return_id and pr.tenant_id = _tenant_id
        and private.can_access_branch((select auth.uid()), pr.tenant_id, pr.branch_id)
    );
$$;

create or replace function private.can_access_sale_refund_record(_tenant_id uuid, _refund_id uuid)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, private, pg_temp
as $$
  select (select auth.uid()) is not null
    and exists (
      select 1 from public.sale_refunds r
      where r.id = _refund_id and r.tenant_id = _tenant_id
        and private.can_access_branch((select auth.uid()), r.tenant_id, r.branch_id)
    );
$$;

revoke all on function private.is_company_member(uuid, uuid) from public, anon;
revoke all on function private.can_access_employee_record(uuid, uuid) from public, anon;
revoke all on function private.can_access_payroll_run_record(uuid, uuid) from public, anon;
revoke all on function private.can_access_sale_record(uuid, uuid) from public, anon;
revoke all on function private.can_access_purchase_record(uuid, uuid) from public, anon;
revoke all on function private.can_access_purchase_return_record(uuid, uuid) from public, anon;
revoke all on function private.can_access_sale_refund_record(uuid, uuid) from public, anon;
grant execute on function private.is_company_member(uuid, uuid) to authenticated, service_role;
grant execute on function private.can_access_employee_record(uuid, uuid) to authenticated, service_role;
grant execute on function private.can_access_payroll_run_record(uuid, uuid) to authenticated, service_role;
grant execute on function private.can_access_sale_record(uuid, uuid) to authenticated, service_role;
grant execute on function private.can_access_purchase_record(uuid, uuid) to authenticated, service_role;
grant execute on function private.can_access_purchase_return_record(uuid, uuid) to authenticated, service_role;
grant execute on function private.can_access_sale_refund_record(uuid, uuid) to authenticated, service_role;

-- Tables with a required branch_id.
do $$
declare
  t text;
begin
  foreach t in array array[
    'cash_sessions',
    'customer_payments',
    'inventory',
    'inventory_transactions',
    'purchase_returns',
    'purchases',
    'sale_refunds',
    'sales',
    'supplier_payments'
  ] loop
    execute format('drop policy if exists company_boundary_%I_select on public.%I', t, t);
    execute format('create policy company_boundary_%I_select on public.%I as restrictive for select to authenticated using (private.can_access_branch((select auth.uid()), tenant_id, branch_id))', t, t);

    execute format('drop policy if exists company_boundary_%I_insert on public.%I', t, t);
    execute format('create policy company_boundary_%I_insert on public.%I as restrictive for insert to authenticated with check (private.can_access_branch((select auth.uid()), tenant_id, branch_id))', t, t);

    execute format('drop policy if exists company_boundary_%I_update on public.%I', t, t);
    execute format('create policy company_boundary_%I_update on public.%I as restrictive for update to authenticated using (private.can_access_branch((select auth.uid()), tenant_id, branch_id)) with check (private.can_access_branch((select auth.uid()), tenant_id, branch_id))', t, t);

    execute format('drop policy if exists company_boundary_%I_delete on public.%I', t, t);
    execute format('create policy company_boundary_%I_delete on public.%I as restrictive for delete to authenticated using (private.can_access_branch((select auth.uid()), tenant_id, branch_id))', t, t);
  end loop;
end $$;

-- Tables whose branch is nullable or which also carry a company identifier.
drop policy if exists company_boundary_departments_select on public.departments;
create policy company_boundary_departments_select on public.departments as restrictive for select to authenticated
using (
  private.can_access_branch((select auth.uid()), tenant_id, branch_id)
  or private.is_company_member(tenant_id, company_id)
  or public.is_super_owner((select auth.uid()))
);
drop policy if exists company_boundary_departments_insert on public.departments;
create policy company_boundary_departments_insert on public.departments as restrictive for insert to authenticated
with check (
  private.can_access_branch((select auth.uid()), tenant_id, branch_id)
  or private.is_company_member(tenant_id, company_id)
  or public.is_super_owner((select auth.uid()))
);
drop policy if exists company_boundary_departments_update on public.departments;
create policy company_boundary_departments_update on public.departments as restrictive for update to authenticated
using (
  private.can_access_branch((select auth.uid()), tenant_id, branch_id)
  or private.is_company_member(tenant_id, company_id)
  or public.is_super_owner((select auth.uid()))
)
with check (
  private.can_access_branch((select auth.uid()), tenant_id, branch_id)
  or private.is_company_member(tenant_id, company_id)
  or public.is_super_owner((select auth.uid()))
);
drop policy if exists company_boundary_departments_delete on public.departments;
create policy company_boundary_departments_delete on public.departments as restrictive for delete to authenticated
using (
  private.can_access_branch((select auth.uid()), tenant_id, branch_id)
  or private.is_company_member(tenant_id, company_id)
  or public.is_super_owner((select auth.uid()))
);

drop policy if exists company_boundary_employees_select on public.employees;
create policy company_boundary_employees_select on public.employees as restrictive for select to authenticated
using (
  user_id = (select auth.uid())
  or (branch_id is not null and private.can_access_branch((select auth.uid()), tenant_id, branch_id))
  or (branch_id is null and private.can_access_creator_company(tenant_id, created_by))
  or public.is_super_owner((select auth.uid()))
);
drop policy if exists company_boundary_employees_insert on public.employees;
create policy company_boundary_employees_insert on public.employees as restrictive for insert to authenticated
with check (
  (branch_id is not null and private.can_access_branch((select auth.uid()), tenant_id, branch_id))
  or (branch_id is null and private.can_access_creator_company(tenant_id, created_by))
  or public.is_super_owner((select auth.uid()))
);
drop policy if exists company_boundary_employees_update on public.employees;
create policy company_boundary_employees_update on public.employees as restrictive for update to authenticated
using (
  user_id = (select auth.uid())
  or (branch_id is not null and private.can_access_branch((select auth.uid()), tenant_id, branch_id))
  or (branch_id is null and private.can_access_creator_company(tenant_id, created_by))
  or public.is_super_owner((select auth.uid()))
)
with check (
  user_id = (select auth.uid())
  or (branch_id is not null and private.can_access_branch((select auth.uid()), tenant_id, branch_id))
  or (branch_id is null and private.can_access_creator_company(tenant_id, created_by))
  or public.is_super_owner((select auth.uid()))
);
drop policy if exists company_boundary_employees_delete on public.employees;
create policy company_boundary_employees_delete on public.employees as restrictive for delete to authenticated
using (
  (branch_id is not null and private.can_access_branch((select auth.uid()), tenant_id, branch_id))
  or (branch_id is null and private.can_access_creator_company(tenant_id, created_by))
  or public.is_super_owner((select auth.uid()))
);

drop policy if exists company_boundary_expenses_select on public.expenses;
create policy company_boundary_expenses_select on public.expenses as restrictive for select to authenticated
using (
  (branch_id is not null and private.can_access_branch((select auth.uid()), tenant_id, branch_id))
  or (branch_id is null and private.can_access_creator_company(tenant_id, user_id))
  or public.is_super_owner((select auth.uid()))
);
drop policy if exists company_boundary_expenses_insert on public.expenses;
create policy company_boundary_expenses_insert on public.expenses as restrictive for insert to authenticated
with check (
  (branch_id is not null and private.can_access_branch((select auth.uid()), tenant_id, branch_id))
  or (branch_id is null and private.can_access_creator_company(tenant_id, user_id))
  or public.is_super_owner((select auth.uid()))
);
drop policy if exists company_boundary_expenses_update on public.expenses;
create policy company_boundary_expenses_update on public.expenses as restrictive for update to authenticated
using (
  (branch_id is not null and private.can_access_branch((select auth.uid()), tenant_id, branch_id))
  or (branch_id is null and private.can_access_creator_company(tenant_id, user_id))
  or public.is_super_owner((select auth.uid()))
)
with check (
  (branch_id is not null and private.can_access_branch((select auth.uid()), tenant_id, branch_id))
  or (branch_id is null and private.can_access_creator_company(tenant_id, user_id))
  or public.is_super_owner((select auth.uid()))
);
drop policy if exists company_boundary_expenses_delete on public.expenses;
create policy company_boundary_expenses_delete on public.expenses as restrictive for delete to authenticated
using (
  (branch_id is not null and private.can_access_branch((select auth.uid()), tenant_id, branch_id))
  or (branch_id is null and private.can_access_creator_company(tenant_id, user_id))
  or public.is_super_owner((select auth.uid()))
);

drop policy if exists company_boundary_payroll_runs_select on public.payroll_runs;
create policy company_boundary_payroll_runs_select on public.payroll_runs as restrictive for select to authenticated
using (
  (branch_id is not null and private.can_access_branch((select auth.uid()), tenant_id, branch_id))
  or (branch_id is null and private.can_access_creator_company(tenant_id, created_by))
  or public.is_super_owner((select auth.uid()))
);
drop policy if exists company_boundary_payroll_runs_insert on public.payroll_runs;
create policy company_boundary_payroll_runs_insert on public.payroll_runs as restrictive for insert to authenticated
with check (
  (branch_id is not null and private.can_access_branch((select auth.uid()), tenant_id, branch_id))
  or (branch_id is null and private.can_access_creator_company(tenant_id, created_by))
  or public.is_super_owner((select auth.uid()))
);
drop policy if exists company_boundary_payroll_runs_update on public.payroll_runs;
create policy company_boundary_payroll_runs_update on public.payroll_runs as restrictive for update to authenticated
using (
  (branch_id is not null and private.can_access_branch((select auth.uid()), tenant_id, branch_id))
  or (branch_id is null and private.can_access_creator_company(tenant_id, created_by))
  or public.is_super_owner((select auth.uid()))
)
with check (
  (branch_id is not null and private.can_access_branch((select auth.uid()), tenant_id, branch_id))
  or (branch_id is null and private.can_access_creator_company(tenant_id, created_by))
  or public.is_super_owner((select auth.uid()))
);
drop policy if exists company_boundary_payroll_runs_delete on public.payroll_runs;
create policy company_boundary_payroll_runs_delete on public.payroll_runs as restrictive for delete to authenticated
using (
  (branch_id is not null and private.can_access_branch((select auth.uid()), tenant_id, branch_id))
  or (branch_id is null and private.can_access_creator_company(tenant_id, created_by))
  or public.is_super_owner((select auth.uid()))
);

-- HR records inherit the employee's company through the employee's branch.
do $$
declare
  t text;
begin
  foreach t in array array['attendance', 'bonuses', 'deductions', 'leave_requests'] loop
    execute format('drop policy if exists company_boundary_%I_select on public.%I', t, t);
    execute format('create policy company_boundary_%I_select on public.%I as restrictive for select to authenticated using (private.can_access_employee_record(tenant_id, employee_id))', t, t);

    execute format('drop policy if exists company_boundary_%I_insert on public.%I', t, t);
    execute format('create policy company_boundary_%I_insert on public.%I as restrictive for insert to authenticated with check (private.can_access_employee_record(tenant_id, employee_id))', t, t);

    execute format('drop policy if exists company_boundary_%I_update on public.%I', t, t);
    execute format('create policy company_boundary_%I_update on public.%I as restrictive for update to authenticated using (private.can_access_employee_record(tenant_id, employee_id)) with check (private.can_access_employee_record(tenant_id, employee_id))', t, t);

    execute format('drop policy if exists company_boundary_%I_delete on public.%I', t, t);
    execute format('create policy company_boundary_%I_delete on public.%I as restrictive for delete to authenticated using (private.can_access_employee_record(tenant_id, employee_id))', t, t);
  end loop;
end $$;

drop policy if exists company_boundary_payroll_items_select on public.payroll_items;
create policy company_boundary_payroll_items_select on public.payroll_items as restrictive for select to authenticated
using (
  private.can_access_employee_record(tenant_id, employee_id)
  or private.can_access_payroll_run_record(tenant_id, payroll_run_id)
);
drop policy if exists company_boundary_payroll_items_insert on public.payroll_items;
create policy company_boundary_payroll_items_insert on public.payroll_items as restrictive for insert to authenticated
with check (
  private.can_access_employee_record(tenant_id, employee_id)
  or private.can_access_payroll_run_record(tenant_id, payroll_run_id)
);
drop policy if exists company_boundary_payroll_items_update on public.payroll_items;
create policy company_boundary_payroll_items_update on public.payroll_items as restrictive for update to authenticated
using (
  private.can_access_employee_record(tenant_id, employee_id)
  or private.can_access_payroll_run_record(tenant_id, payroll_run_id)
)
with check (
  private.can_access_employee_record(tenant_id, employee_id)
  or private.can_access_payroll_run_record(tenant_id, payroll_run_id)
);
drop policy if exists company_boundary_payroll_items_delete on public.payroll_items;
create policy company_boundary_payroll_items_delete on public.payroll_items as restrictive for delete to authenticated
using (
  private.can_access_employee_record(tenant_id, employee_id)
  or private.can_access_payroll_run_record(tenant_id, payroll_run_id)
);

-- Child rows inherit the company boundary of their parent transaction.
do $$
declare
  t text;
  fn text;
  parent_col text;
begin
  for t, fn, parent_col in
    select * from (values
      ('payments', 'private.can_access_sale_record', 'sale_id'),
      ('sale_items', 'private.can_access_sale_record', 'sale_id'),
      ('purchase_items', 'private.can_access_purchase_record', 'purchase_id'),
      ('purchase_return_items', 'private.can_access_purchase_return_record', 'purchase_return_id'),
      ('sale_refund_items', 'private.can_access_sale_refund_record', 'refund_id')
    ) as x(table_name, helper, parent_column)
  loop
    execute format('drop policy if exists company_boundary_%I_select on public.%I', t, t);
    execute format('create policy company_boundary_%I_select on public.%I as restrictive for select to authenticated using (%s(tenant_id, %I))', t, t, fn, parent_col);

    execute format('drop policy if exists company_boundary_%I_insert on public.%I', t, t);
    execute format('create policy company_boundary_%I_insert on public.%I as restrictive for insert to authenticated with check (%s(tenant_id, %I))', t, t, fn, parent_col);

    execute format('drop policy if exists company_boundary_%I_update on public.%I', t, t);
    execute format('create policy company_boundary_%I_update on public.%I as restrictive for update to authenticated using (%s(tenant_id, %I)) with check (%s(tenant_id, %I))', t, t, fn, parent_col, fn, parent_col);

    execute format('drop policy if exists company_boundary_%I_delete on public.%I', t, t);
    execute format('create policy company_boundary_%I_delete on public.%I as restrictive for delete to authenticated using (%s(tenant_id, %I))', t, t, fn, parent_col);
  end loop;
end $$;

-- Company membership also bounds access to staff profiles, role memberships, audit logs, and login history.
drop policy if exists company_boundary_profiles_select on public.profiles;
create policy company_boundary_profiles_select on public.profiles as restrictive for select to authenticated
using (
  id = (select auth.uid())
  or private.can_access_creator_company(tenant_id, id)
  or public.is_super_owner((select auth.uid()))
);
drop policy if exists company_boundary_profiles_update on public.profiles;
create policy company_boundary_profiles_update on public.profiles as restrictive for update to authenticated
using (
  id = (select auth.uid())
  or private.can_access_creator_company(tenant_id, id)
  or public.is_super_owner((select auth.uid()))
)
with check (
  id = (select auth.uid())
  or private.can_access_creator_company(tenant_id, id)
  or public.is_super_owner((select auth.uid()))
);

drop policy if exists company_boundary_user_roles_select on public.user_roles;
create policy company_boundary_user_roles_select on public.user_roles as restrictive for select to authenticated
using (
  user_id = (select auth.uid())
  or private.can_access_creator_company(tenant_id, user_id)
  or public.is_super_owner((select auth.uid()))
);

drop policy if exists company_boundary_audit_logs_select on public.audit_logs;
create policy company_boundary_audit_logs_select on public.audit_logs as restrictive for select to authenticated
using (
  public.is_super_owner((select auth.uid()))
  or private.can_access_creator_company(tenant_id, user_id)
);

drop policy if exists company_boundary_login_history_select on public.login_history;
create policy company_boundary_login_history_select on public.login_history as restrictive for select to authenticated
using (
  user_id = (select auth.uid())
  or public.is_super_owner((select auth.uid()))
  or private.can_access_creator_company(tenant_id, user_id)
);

drop policy if exists company_boundary_user_permission_overrides_select on public.user_permission_overrides;
create policy company_boundary_user_permission_overrides_select on public.user_permission_overrides as restrictive for select to authenticated
using (
  user_id = (select auth.uid())
  or public.is_super_owner((select auth.uid()))
  or private.can_access_creator_company(tenant_id, user_id)
);

commit;


-- =====================================================================

-- SOURCE MIGRATION: 20261118000004_tighten_company_compound_scope_checks.sql
-- =====================================================================

-- Tighten compound company references: every populated scope must match the signed-in user's company.
begin;

drop policy if exists company_boundary_departments_select on public.departments;
create policy company_boundary_departments_select on public.departments as restrictive for select to authenticated
using (
  (
    (branch_id is null or private.can_access_branch((select auth.uid()), tenant_id, branch_id))
    and (company_id is null or private.is_company_member(tenant_id, company_id))
    and (branch_id is not null or company_id is not null)
  )
  or public.is_super_owner((select auth.uid()))
);

drop policy if exists company_boundary_departments_insert on public.departments;
create policy company_boundary_departments_insert on public.departments as restrictive for insert to authenticated
with check (
  (
    (branch_id is null or private.can_access_branch((select auth.uid()), tenant_id, branch_id))
    and (company_id is null or private.is_company_member(tenant_id, company_id))
    and (branch_id is not null or company_id is not null)
  )
  or public.is_super_owner((select auth.uid()))
);

drop policy if exists company_boundary_departments_update on public.departments;
create policy company_boundary_departments_update on public.departments as restrictive for update to authenticated
using (
  (
    (branch_id is null or private.can_access_branch((select auth.uid()), tenant_id, branch_id))
    and (company_id is null or private.is_company_member(tenant_id, company_id))
    and (branch_id is not null or company_id is not null)
  )
  or public.is_super_owner((select auth.uid()))
)
with check (
  (
    (branch_id is null or private.can_access_branch((select auth.uid()), tenant_id, branch_id))
    and (company_id is null or private.is_company_member(tenant_id, company_id))
    and (branch_id is not null or company_id is not null)
  )
  or public.is_super_owner((select auth.uid()))
);

drop policy if exists company_boundary_departments_delete on public.departments;
create policy company_boundary_departments_delete on public.departments as restrictive for delete to authenticated
using (
  (
    (branch_id is null or private.can_access_branch((select auth.uid()), tenant_id, branch_id))
    and (company_id is null or private.is_company_member(tenant_id, company_id))
    and (branch_id is not null or company_id is not null)
  )
  or public.is_super_owner((select auth.uid()))
);

drop policy if exists company_boundary_payroll_items_select on public.payroll_items;
create policy company_boundary_payroll_items_select on public.payroll_items as restrictive for select to authenticated
using (
  private.can_access_employee_record(tenant_id, employee_id)
  and private.can_access_payroll_run_record(tenant_id, payroll_run_id)
);

drop policy if exists company_boundary_payroll_items_insert on public.payroll_items;
create policy company_boundary_payroll_items_insert on public.payroll_items as restrictive for insert to authenticated
with check (
  private.can_access_employee_record(tenant_id, employee_id)
  and private.can_access_payroll_run_record(tenant_id, payroll_run_id)
);

drop policy if exists company_boundary_payroll_items_update on public.payroll_items;
create policy company_boundary_payroll_items_update on public.payroll_items as restrictive for update to authenticated
using (
  private.can_access_employee_record(tenant_id, employee_id)
  and private.can_access_payroll_run_record(tenant_id, payroll_run_id)
)
with check (
  private.can_access_employee_record(tenant_id, employee_id)
  and private.can_access_payroll_run_record(tenant_id, payroll_run_id)
);

drop policy if exists company_boundary_payroll_items_delete on public.payroll_items;
create policy company_boundary_payroll_items_delete on public.payroll_items as restrictive for delete to authenticated
using (
  private.can_access_employee_record(tenant_id, employee_id)
  and private.can_access_payroll_run_record(tenant_id, payroll_run_id)
);

commit;


-- =====================================================================

-- SOURCE MIGRATION: 20261118000005_index_company_creator_foreign_keys.sql
-- =====================================================================

-- Cover the newly introduced company/creator foreign keys with matching indexes.
begin;

create index if not exists branches_company_id_idx
  on public.branches (company_id);

create index if not exists customer_payments_branch_tenant_idx
  on public.customer_payments (branch_id, tenant_id);

create index if not exists customer_payments_created_by_idx
  on public.customer_payments (created_by);

create index if not exists customer_payments_customer_tenant_idx
  on public.customer_payments (customer_id, tenant_id);

create index if not exists customer_payments_sale_customer_tenant_idx
  on public.customer_payments (sale_id, customer_id, tenant_id);

create index if not exists customer_payments_session_tenant_branch_idx
  on public.customer_payments (cash_session_id, tenant_id, branch_id);

create index if not exists customers_created_by_idx
  on public.customers (created_by);

create index if not exists products_created_by_idx
  on public.products (created_by);

create index if not exists sales_customer_tenant_idx
  on public.sales (customer_id, tenant_id);

create index if not exists suppliers_created_by_idx
  on public.suppliers (created_by);

commit;


-- =====================================================================

-- SOURCE MIGRATION: 20261118000006_platform_branding_and_notification_reads.sql
-- =====================================================================

-- Platform-wide branding and per-user notification read state.
-- Additive only: existing notification rows and tenant data are preserved.
create table if not exists public.platform_branding (
  id boolean primary key default true check (id),
  brand_name text not null default 'إدارة الوتيري بلس',
  phone text,
  promotional_text text,
  website_url text,
  logo_url text,
  enabled boolean not null default true,
  placement text not null default 'footer' check (placement in ('footer','header','both')),
  updated_by uuid references auth.users(id) on delete set null,
  updated_at timestamptz not null default now()
);

alter table public.platform_branding enable row level security;
drop policy if exists "platform branding readable by authenticated" on public.platform_branding;
create policy "platform branding readable by authenticated"
  on public.platform_branding for select to authenticated using (true);
drop policy if exists "platform branding managed by super owner" on public.platform_branding;
create policy "platform branding managed by super owner"
  on public.platform_branding for all to authenticated
  using (public.is_super_owner((select auth.uid())))
  with check (public.is_super_owner((select auth.uid())));

create table if not exists public.notification_reads (
  notification_id uuid not null references public.notifications(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  read_at timestamptz not null default now(),
  primary key (notification_id, user_id)
);
create index if not exists notification_reads_user_read_at_idx
  on public.notification_reads(user_id, read_at desc);
alter table public.notification_reads enable row level security;
drop policy if exists "users read own notification receipts" on public.notification_reads;
create policy "users read own notification receipts"
  on public.notification_reads for select to authenticated
  using (user_id = (select auth.uid()));
drop policy if exists "users create own notification receipts" on public.notification_reads;
create policy "users create own notification receipts"
  on public.notification_reads for insert to authenticated
  with check (
    user_id = (select auth.uid())
    and exists (select 1 from public.notifications n where n.id = notification_id)
  );
drop policy if exists "users update own notification receipts" on public.notification_reads;
create policy "users update own notification receipts"
  on public.notification_reads for update to authenticated
  using (user_id = (select auth.uid()))
  with check (
    user_id = (select auth.uid())
    and exists (select 1 from public.notifications n where n.id = notification_id)
  );
drop policy if exists "users delete own notification receipts" on public.notification_reads;
create policy "users delete own notification receipts"
  on public.notification_reads for delete to authenticated
  using (user_id = (select auth.uid()));

grant select on public.platform_branding to authenticated;
grant insert, update, delete on public.platform_branding to authenticated;
grant select, insert, update, delete on public.notification_reads to authenticated;


-- =====================================================================

-- SOURCE MIGRATION: 20261119000001_customer_credit_sale_cost_snapshot.sql
-- =====================================================================

-- Preserve the product cost at the time of customer credit/partial-payment sales.
-- Additive forward fix; historical NULL snapshots are intentionally not backfilled.
begin;

create or replace function public.create_sale_with_customer(
  _tenant_id uuid,
  _branch_id uuid,
  _cashier_id uuid,
  _session_id uuid,
  _discount numeric,
  _customer_id uuid,
  _paid_amount numeric,
  _paid_method public.payment_method,
  _items jsonb
) returns public.sales
language plpgsql
security definer
set search_path = pg_catalog, public, private, pg_temp
as $function$
declare
  v_tax_rate numeric(5,2);
  v_subtotal numeric(12,2) := 0;
  v_discount numeric(12,2);
  v_taxable numeric(12,2);
  v_tax_amount numeric(12,2);
  v_total numeric(12,2);
  v_paid numeric(12,2);
  v_new_debt numeric(12,2);
  v_existing_debt numeric(14,2);
  v_customer public.customers%rowtype;
  v_item jsonb;
  v_product public.products%rowtype;
  v_product_id uuid;
  v_quantity numeric(12,3);
  v_sale public.sales%rowtype;
begin
  if auth.uid() is null or auth.uid() <> _cashier_id then
    raise exception 'Authenticated cashier identity mismatch' using errcode='42501';
  end if;
  if not public.has_permission(auth.uid(),_tenant_id,'pos.create_sale') then
    raise exception 'Permission denied: pos.create_sale' using errcode='42501';
  end if;
  if not private.can_access_branch(auth.uid(),_tenant_id,_branch_id) then
    raise exception 'You cannot create sales in this branch' using errcode='42501';
  end if;
  if not exists (
    select 1 from public.cash_sessions cs
     where cs.id=_session_id and cs.tenant_id=_tenant_id
       and cs.branch_id=_branch_id and cs.cashier_id=_cashier_id and cs.status='open'
     for update
  ) then
    raise exception 'An open cashier session for this branch is required' using errcode='55000';
  end if;
  if jsonb_typeof(_items)<>'array' or jsonb_array_length(_items)=0 or jsonb_array_length(_items)>300 then
    raise exception 'Sale must contain between 1 and 300 items' using errcode='22023';
  end if;
  if _paid_amount is null or _paid_amount<0 or _paid_amount='NaN'::numeric
     or _paid_method not in ('cash','card','transfer') then
    raise exception 'Invalid initial payment' using errcode='22023';
  end if;

  if _customer_id is not null then
    select * into v_customer from public.customers
     where id=_customer_id and tenant_id=_tenant_id and is_active=true
     for update;
    if not found then raise exception 'Customer is unavailable or belongs to another tenant' using errcode='23503'; end if;
  end if;

  select tax_rate into v_tax_rate from public.tenants where id=_tenant_id;
  if not found then raise exception 'Tenant not found' using errcode='P0002'; end if;

  for v_item in
    select value from jsonb_array_elements(_items) order by (value->>'product_id')::uuid
  loop
    v_product_id := (v_item->>'product_id')::uuid;
    v_quantity := (v_item->>'quantity')::numeric;
    if v_quantity is null or v_quantity<=0 or v_quantity>999999.999 then
      raise exception 'Invalid item quantity' using errcode='22023';
    end if;
    select * into v_product from public.products
     where id=v_product_id and tenant_id=_tenant_id and is_active=true for update;
    if not found then raise exception 'Product is unavailable or belongs to another tenant' using errcode='23503'; end if;
    v_subtotal := v_subtotal + round(v_product.sale_price*v_quantity,2);
  end loop;

  v_discount := coalesce(_discount,0);
  if v_discount<0 or v_discount>v_subtotal then raise exception 'Discount must be between zero and subtotal' using errcode='22023'; end if;
  v_taxable := greatest(v_subtotal-v_discount,0);
  v_tax_amount := round(v_taxable*(v_tax_rate/100),2);
  v_total := round(v_taxable+v_tax_amount,2);
  if _paid_amount>v_total then raise exception 'Initial payment exceeds invoice total' using errcode='22023'; end if;
  if _customer_id is null and _paid_amount<>v_total then
    raise exception 'Select a customer for credit or partial payment' using errcode='22023';
  end if;

  v_paid := round(_paid_amount,2);
  v_new_debt := greatest(v_total-v_paid,0);
  if _customer_id is not null and v_new_debt>0 then
    select coalesce(sum(
      greatest(s.total
        - coalesce((select sum(p.amount) from public.payments p where p.sale_id=s.id and p.tenant_id=s.tenant_id),0)
        - coalesce((select sum(cp.amount) from public.customer_payments cp where cp.sale_id=s.id and cp.tenant_id=s.tenant_id),0)
        - coalesce((select sum(r.total) from public.sale_refunds r where r.sale_id=s.id and r.tenant_id=s.tenant_id),0),0)
    ),0)
    into v_existing_debt
    from public.sales s
    where s.tenant_id=_tenant_id and s.customer_id=_customer_id and s.status='completed';

    if v_existing_debt+v_new_debt>v_customer.credit_limit then
      raise exception 'Customer credit limit exceeded. Available credit: %',
        greatest(v_customer.credit_limit-v_existing_debt,0) using errcode='22023';
    end if;
  end if;

  insert into public.sales(
    tenant_id,branch_id,cashier_id,session_id,invoice_no,
    subtotal,discount,tax_amount,total,payment_method,customer_id
  ) values (
    _tenant_id,_branch_id,_cashier_id,_session_id,0,
    v_subtotal,v_discount,v_tax_amount,v_total,
    case when v_paid=v_total then _paid_method when v_paid=0 then 'credit'::public.payment_method else 'mixed'::public.payment_method end,
    _customer_id
  ) returning * into v_sale;

  for v_item in
    select value from jsonb_array_elements(_items) order by (value->>'product_id')::uuid
  loop
    v_product_id := (v_item->>'product_id')::uuid;
    v_quantity := (v_item->>'quantity')::numeric;
    select * into v_product from public.products
     where id=v_product_id and tenant_id=_tenant_id and is_active=true for update;
    if not found then raise exception 'Product became unavailable during checkout' using errcode='23503'; end if;
    insert into public.sale_items(
      tenant_id,sale_id,product_id,product_name,quantity,unit_price,tax_rate,line_total,cost_price_snapshot
    )
    values(
      _tenant_id,v_sale.id,v_product.id,v_product.name,v_quantity,v_product.sale_price,v_tax_rate,
      round(v_product.sale_price*v_quantity,2),v_product.cost_price
    );
  end loop;

  if v_paid>0 then
    insert into public.payments(tenant_id,sale_id,method,amount)
    values(_tenant_id,v_sale.id,_paid_method,v_paid);
  end if;
  return v_sale;
end;
$function$;

revoke all on function public.create_sale_with_customer(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb) from public,anon;
grant execute on function public.create_sale_with_customer(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb) to authenticated,service_role;

commit;



-- =====================================================================

-- SOURCE MIGRATION: 20261119000002_scope_customer_payment_idempotency.sql
-- =====================================================================

-- Prevent idempotency-key replay from disclosing another user's customer payment.
-- Preserve legitimate retries for the same actor, tenant, sale, and accessible branch.
begin;

create or replace function public.record_customer_payment(
  _tenant_id uuid,
  _sale_id uuid,
  _amount numeric,
  _method public.payment_method,
  _cash_session_id uuid,
  _reference text,
  _notes text,
  _idempotency_key uuid
) returns public.customer_payments
language plpgsql
security definer
set search_path = pg_catalog, public, private, pg_temp
as $function$
declare
  v_sale public.sales%rowtype;
  v_customer public.customers%rowtype;
  v_existing public.customer_payments%rowtype;
  v_paid numeric(14,2);
  v_due numeric(14,2);
  v_session public.cash_sessions%rowtype;
  v_result public.customer_payments%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required' using errcode='42501'; end if;
  if _amount is null or _amount <= 0 or _amount = 'NaN'::numeric
     or _idempotency_key is null or _method not in ('cash','card','transfer') then
    raise exception 'Invalid customer payment data' using errcode='22023';
  end if;
  if not public.has_permission(auth.uid(), _tenant_id, 'customers.manage') then
    raise exception 'Permission denied: customers.manage' using errcode='42501';
  end if;

  select * into v_existing from public.customer_payments
   where tenant_id=_tenant_id and idempotency_key=_idempotency_key;
  if found then
    if v_existing.created_by is distinct from auth.uid()
       or v_existing.sale_id is distinct from _sale_id
       or not private.can_access_branch(auth.uid(), _tenant_id, v_existing.branch_id) then
      raise exception 'Idempotency key is already used by another payment context' using errcode='42501';
    end if;
    return v_existing;
  end if;

  select * into v_sale from public.sales
   where id=_sale_id and tenant_id=_tenant_id for update;
  if not found or v_sale.customer_id is null or v_sale.status <> 'completed' then
    raise exception 'Customer invoice not found or not collectible' using errcode='P0002';
  end if;
  if not private.can_access_branch(auth.uid(), _tenant_id, v_sale.branch_id) then
    raise exception 'Branch access denied' using errcode='42501';
  end if;
  select * into v_customer from public.customers
   where id=v_sale.customer_id and tenant_id=_tenant_id for update;
  if not found then raise exception 'Customer not found' using errcode='P0002'; end if;

  select coalesce(sum(p.amount),0) into v_paid from public.payments p
   where p.sale_id=_sale_id and p.tenant_id=_tenant_id;
  select v_paid + coalesce(sum(cp.amount),0) into v_paid
   from public.customer_payments cp where cp.sale_id=_sale_id and cp.tenant_id=_tenant_id;
  select coalesce(sum(r.total),0) into v_due from public.sale_refunds r
   where r.sale_id=_sale_id and r.tenant_id=_tenant_id;
  v_due := greatest(round(v_sale.total - v_paid - v_due,2),0);
  if _amount > v_due then raise exception 'Payment exceeds outstanding invoice balance' using errcode='22023'; end if;

  if _method='cash' then
    if _cash_session_id is null then raise exception 'Cash collection requires an open cashier session' using errcode='22023'; end if;
    select * into v_session from public.cash_sessions
     where id=_cash_session_id and tenant_id=_tenant_id and branch_id=v_sale.branch_id
     for update;
    if not found or v_session.status <> 'open' then
      raise exception 'Cash session is not open for this branch' using errcode='55000';
    end if;
    if v_session.cashier_id <> auth.uid()
       and not private.is_tenant_admin(auth.uid(),_tenant_id)
       and not public.is_super_owner(auth.uid()) then
      raise exception 'Cannot use another cashier session' using errcode='42501';
    end if;
  elsif _cash_session_id is not null then
    raise exception 'Only cash collections can use a cash session' using errcode='22023';
  end if;

  insert into public.customer_payments(
    tenant_id,branch_id,customer_id,sale_id,amount,method,cash_session_id,
    reference,notes,idempotency_key,created_by
  ) values (
    _tenant_id,v_sale.branch_id,v_sale.customer_id,_sale_id,_amount,_method,
    _cash_session_id,nullif(btrim(_reference),''),nullif(btrim(_notes),''),
    _idempotency_key,auth.uid()
  ) returning * into v_result;
  return v_result;
end;
$function$;

revoke all on function public.record_customer_payment(uuid,uuid,numeric,public.payment_method,uuid,text,text,uuid) from public,anon;
grant execute on function public.record_customer_payment(uuid,uuid,numeric,public.payment_method,uuid,text,text,uuid) to authenticated,service_role;

commit;



-- =====================================================================

-- SOURCE MIGRATION: 20261119000003_scope_cash_session_close_to_branch.sql
-- =====================================================================

-- Enforce company/branch scope before allowing a manager to close another cashier's session.
-- Keeps the existing cashier-or-tenant-admin rule while restricting tenant admins to their assigned company.
begin;

create or replace function public.close_cash_session(_session_id uuid, _closing_balance numeric)
returns public.cash_sessions
language plpgsql
security definer
set search_path = pg_catalog, public, private, pg_temp
as $function$
declare
  v_session public.cash_sessions%rowtype;
  v_expected numeric(12,2);
begin
  if auth.uid() is null then raise exception 'Authentication required' using errcode = '42501'; end if;
  if _closing_balance is null or _closing_balance < 0 or _closing_balance = 'NaN'::numeric then
    raise exception 'Closing balance must be zero or greater' using errcode = '22023';
  end if;
  select * into v_session from public.cash_sessions where id = _session_id for update;
  if not found then raise exception 'Cash session not found' using errcode = 'P0002'; end if;
  if not public.has_permission(auth.uid(), v_session.tenant_id, 'cash.close') then
    raise exception 'Permission denied: cash.close' using errcode = '42501';
  end if;
  if v_session.status <> 'open' then raise exception 'Cash session is already closed' using errcode = '55000'; end if;

  if not private.can_access_branch(auth.uid(), v_session.tenant_id, v_session.branch_id) then
    raise exception 'Branch access denied' using errcode = '42501';
  end if;
  if auth.uid() <> v_session.cashier_id and not private.is_tenant_admin(auth.uid(), v_session.tenant_id) then
    raise exception 'You cannot close this cashier session' using errcode = '42501';
  end if;

  select round(
      v_session.opening_balance
      + coalesce((select sum(p.amount) from public.payments p
        join public.sales s on s.id = p.sale_id
        where s.session_id = v_session.id and s.tenant_id = v_session.tenant_id
          and s.status in ('completed','refunded') and p.method = 'cash'), 0)
      - coalesce((select sum(r.total) from public.sale_refunds r
        where r.cash_session_id = v_session.id and r.tenant_id = v_session.tenant_id
          and r.refund_method = 'cash'), 0)
      - coalesce((select sum(sp.amount) from public.supplier_payments sp
        where sp.cash_session_id = v_session.id and sp.tenant_id = v_session.tenant_id
          and sp.branch_id = v_session.branch_id and sp.payment_method = 'cash'), 0)
      - coalesce((select sum(cp.amount) from public.customer_payments cp
        where cp.cash_session_id = v_session.id and cp.tenant_id = v_session.tenant_id
          and cp.branch_id = v_session.branch_id and cp.method = 'cash'), 0),
      2
    ) into v_expected;
  update public.cash_sessions
     set status = 'closed',
         closing_balance = _closing_balance,
         expected_cash = v_expected,
         cash_difference = round(_closing_balance - v_expected, 2),
         closed_at = now(),
         updated_at = now()
   where id = v_session.id
   returning * into v_session;
  return v_session;
end;
$function$;

revoke all on function public.close_cash_session(uuid,numeric) from public,anon;
grant execute on function public.close_cash_session(uuid,numeric) to authenticated,service_role;

commit;



-- =====================================================================

-- SOURCE MIGRATION: 20261119000004_deduplicate_notification_read_policies_and_index.sql
-- =====================================================================

-- Remove duplicate receipt policies and an identical index introduced by
-- the platform branding/notification-read migration. Keep established
-- title-cased policies and the pre-existing idx_notification_reads_user index.
begin;
drop policy if exists "users read own notification receipts" on public.notification_reads;
drop policy if exists "users create own notification receipts" on public.notification_reads;
drop policy if exists "users update own notification receipts" on public.notification_reads;
drop index if exists public.notification_reads_user_read_at_idx;
commit;

 
-- =====================================================================

-- SOURCE MIGRATION: 20261119000005_index_platform_branding_updated_by.sql
-- =====================================================================

-- Cover the optional updated_by foreign key for platform branding.
-- This index supports efficient auth.users reference checks without indexing NULLs.
create index if not exists platform_branding_updated_by_idx
  on public.platform_branding(updated_by)
  where updated_by is not null;



-- =====================================================================
-- Enforce company boundaries for marketing campaigns and notifications.
-- Also make tenant owners company-wide for branch access while keeping company managers scoped.
begin;

alter table public.marketing_campaigns
  add column if not exists company_id uuid;
alter table public.notifications
  add column if not exists company_id uuid;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname='marketing_campaigns_company_id_fkey'
      and conrelid='public.marketing_campaigns'::regclass
  ) then
    alter table public.marketing_campaigns
      add constraint marketing_campaigns_company_id_fkey
      foreign key (company_id) references public.companies(id) on delete restrict;
  end if;
  if not exists (
    select 1 from pg_constraint
    where conname='notifications_company_id_fkey'
      and conrelid='public.notifications'::regclass
  ) then
    alter table public.notifications
      add constraint notifications_company_id_fkey
      foreign key (company_id) references public.companies(id) on delete restrict;
  end if;
end $$;

create index if not exists marketing_campaigns_tenant_company_status_idx
  on public.marketing_campaigns(tenant_id, company_id, status, sort_order, created_at desc);
create index if not exists notifications_tenant_company_created_idx
  on public.notifications(tenant_id, company_id, created_at desc)
  where company_id is not null;

-- A tenant owner with no company assignment can access all companies in the tenant.
-- Company managers and accountants remain limited to their assigned company.
create or replace function private.can_access_branch(_user_id uuid, _tenant_id uuid, _branch_id uuid)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, private, pg_temp
as $function$
  select
    exists (select 1 from public.super_owners so where so.user_id = _user_id)
    or exists (
      select 1
      from public.user_roles ur
      join public.branches b on b.id = _branch_id and b.tenant_id = _tenant_id
      where ur.user_id = _user_id
        and ur.tenant_id = _tenant_id
        and (
          (ur.role = 'owner' and ur.company_id is null)
          or (ur.role in ('owner','manager','accountant')
              and ur.company_id is not null and ur.company_id = b.company_id)
          or (ur.role in ('manager','accountant')
              and ur.company_id is null and b.company_id is null)
          or (ur.branch_id = _branch_id
              and (ur.company_id is null or ur.company_id = b.company_id))
        )
    );
$function$;
revoke all on function private.can_access_branch(uuid,uuid,uuid) from public, anon;
grant execute on function private.can_access_branch(uuid,uuid,uuid) to authenticated, service_role;

-- Infer and validate the company of every new notification. Existing NULL company_id
-- notifications remain tenant-wide unless their branch/department audience identifies a company.
create or replace function private.enforce_notification_company_scope()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, private, pg_temp
as $function$
declare
  v_uid uuid := auth.uid();
  v_is_super boolean;
  v_is_tenant_owner boolean;
  v_company_count integer;
  v_actor_company uuid;
  v_target_company uuid;
begin
  if v_uid is null then
    raise exception 'Authentication required' using errcode='42501';
  end if;

  v_is_super := exists (select 1 from public.super_owners so where so.user_id=v_uid);

  if tg_op='INSERT' then
    if new.created_by is null then
      new.created_by := v_uid;
    elsif new.created_by is distinct from v_uid and not v_is_super then
      raise exception 'Notification creator must be the authenticated user' using errcode='42501';
    end if;
  elsif new.created_by is distinct from old.created_by and not v_is_super then
    raise exception 'Notification creator is immutable' using errcode='42501';
  end if;

  if new.tenant_id is null then
    if not v_is_super then
      raise exception 'Only the platform owner can create global notifications' using errcode='42501';
    end if;
    return new;
  end if;

  v_is_tenant_owner := exists (
    select 1 from public.user_roles ur
    where ur.user_id=v_uid and ur.tenant_id=new.tenant_id
      and ur.role='owner' and ur.company_id is null
  );

  select count(distinct ur.company_id), min(ur.company_id::text)::uuid
    into v_company_count, v_actor_company
  from public.user_roles ur
  where ur.user_id=v_uid and ur.tenant_id=new.tenant_id
    and ur.role in ('owner','manager') and ur.company_id is not null;

  if not v_is_super and not v_is_tenant_owner then
    if new.company_id is null then
      if v_company_count <> 1 then
        raise exception 'Select a company for this notification' using errcode='42501';
      end if;
      new.company_id := v_actor_company;
    end if;
    if not exists (
      select 1 from public.user_roles ur
      where ur.user_id=v_uid and ur.tenant_id=new.tenant_id
        and ur.company_id=new.company_id and ur.role in ('owner','manager')
    ) then
      raise exception 'You cannot create notifications for another company' using errcode='42501';
    end if;
  end if;

  if new.company_id is not null and not exists (
    select 1 from public.companies c
    where c.id=new.company_id and c.tenant_id=new.tenant_id
  ) then
    raise exception 'Notification company must belong to the same tenant' using errcode='23514';
  end if;

  if new.audience_type='branch' then
    if new.audience_id is null then
      raise exception 'Branch audience requires an audience_id' using errcode='22023';
    end if;
    select b.company_id into v_target_company
    from public.branches b
    where b.id=new.audience_id and b.tenant_id=new.tenant_id;
    if not found then
      raise exception 'Notification branch audience was not found in this tenant' using errcode='23503';
    end if;
    if new.company_id is null then
      new.company_id := v_target_company;
    elsif new.company_id is distinct from v_target_company then
      raise exception 'Notification branch audience belongs to another company' using errcode='42501';
    end if;
  elsif new.audience_type='department' then
    if new.audience_id is null then
      raise exception 'Department audience requires an audience_id' using errcode='22023';
    end if;
    select d.company_id into v_target_company
    from public.departments d
    where d.id=new.audience_id and d.tenant_id=new.tenant_id;
    if not found then
      raise exception 'Notification department audience was not found in this tenant' using errcode='23503';
    end if;
    if new.company_id is null then
      new.company_id := v_target_company;
    elsif new.company_id is distinct from v_target_company then
      raise exception 'Notification department audience belongs to another company' using errcode='42501';
    end if;
  elsif new.audience_type='user' then
    if new.audience_id is null then
      raise exception 'User audience requires an audience_id' using errcode='22023';
    end if;
    if new.company_id is not null and not exists (
      select 1 from public.user_roles ur
      where ur.user_id=new.audience_id and ur.tenant_id=new.tenant_id
        and ur.company_id=new.company_id
    ) then
      raise exception 'Notification user audience belongs to another company' using errcode='42501';
    elsif new.company_id is null and not exists (
      select 1 from public.user_roles ur
      where ur.user_id=new.audience_id and ur.tenant_id=new.tenant_id
    ) and not exists (
      select 1 from public.super_owners so where so.user_id=new.audience_id
    ) then
      raise exception 'Notification user audience is not a member of this tenant' using errcode='23503';
    end if;
  end if;

  return new;
end;
$function$;
revoke all on function private.enforce_notification_company_scope() from public, anon, authenticated;
grant execute on function private.enforce_notification_company_scope() to authenticated, service_role;

drop trigger if exists notifications_enforce_company_scope on public.notifications;
create trigger notifications_enforce_company_scope
before insert or update of tenant_id, company_id, audience_type, audience_id, created_by
on public.notifications
for each row execute function private.enforce_notification_company_scope();

-- Company managers may create/edit notifications only for their company.
-- Tenant owners and the platform owner retain broader management.
drop policy if exists notifications_admin_write on public.notifications;
drop policy if exists notifications_admin_insert on public.notifications;
drop policy if exists notifications_admin_update on public.notifications;
drop policy if exists notifications_admin_delete on public.notifications;

create policy notifications_admin_insert on public.notifications
for insert to authenticated
with check (
  is_super_owner((select auth.uid()))
  or private.user_has_role_in_tenant((select auth.uid()), tenant_id, array['owner','manager'])
);
create policy notifications_admin_update on public.notifications
for update to authenticated
using (
  is_super_owner((select auth.uid()))
  or private.user_has_role_in_tenant((select auth.uid()), tenant_id, array['owner','manager'])
)
with check (
  is_super_owner((select auth.uid()))
  or private.user_has_role_in_tenant((select auth.uid()), tenant_id, array['owner','manager'])
);
create policy notifications_admin_delete on public.notifications
for delete to authenticated
using (
  is_super_owner((select auth.uid()))
  or private.user_has_role_in_tenant((select auth.uid()), tenant_id, array['owner','manager'])
);

drop policy if exists notifications_read on public.notifications;
create policy notifications_read on public.notifications
for select to authenticated
using (
  is_super_owner((select auth.uid()))
  or (
    tenant_id is not null
    and private.is_tenant_member((select auth.uid()), tenant_id)
    and (
      company_id is null
      or exists (
        select 1 from public.user_roles ur
        where ur.user_id=(select auth.uid()) and ur.tenant_id=notifications.tenant_id
          and ur.role='owner' and ur.company_id is null
      )
      or exists (
        select 1 from public.user_roles ur
        where ur.user_id=(select auth.uid()) and ur.tenant_id=notifications.tenant_id
          and ur.company_id=notifications.company_id
      )
    )
    and (
      audience_type='all'
      or (audience_type in ('owner','manager')
          and private.user_has_role_in_tenant((select auth.uid()), tenant_id, array[audience_type]))
      or (audience_type='user' and audience_id=(select auth.uid()))
      or (audience_type='branch' and exists (
        select 1 from public.branches b
        where b.id=notifications.audience_id and b.tenant_id=notifications.tenant_id
          and private.can_access_branch((select auth.uid()), notifications.tenant_id, b.id)
      ))
      or (audience_type='department' and exists (
        select 1 from public.departments d
        where d.id=notifications.audience_id and d.tenant_id=notifications.tenant_id
          and (
            exists (
              select 1 from public.user_roles ur
              where ur.user_id=(select auth.uid()) and ur.tenant_id=notifications.tenant_id
                and ur.department_id=d.id
                and (ur.company_id is null or ur.company_id=d.company_id)
            )
            or exists (
              select 1 from public.user_roles ur
              where ur.user_id=(select auth.uid()) and ur.tenant_id=notifications.tenant_id
                and (
                  (ur.role in ('owner','manager') and ur.company_id is not null and ur.company_id=d.company_id)
                  or (ur.role='owner' and ur.company_id is null)
                )
            )
          )
      ))
    )
  )
);

drop policy if exists company_scope_notifications_select on public.notifications;
create policy company_scope_notifications_select on public.notifications
as restrictive for select to authenticated
using (
  company_id is null
  or is_super_owner((select auth.uid()))
  or exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid()) and ur.tenant_id=notifications.tenant_id
      and ur.role='owner' and ur.company_id is null
  )
  or exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid()) and ur.tenant_id=notifications.tenant_id
      and ur.company_id=notifications.company_id
  )
);

drop policy if exists company_scope_notifications_insert on public.notifications;
create policy company_scope_notifications_insert on public.notifications
as restrictive for insert to authenticated
with check (
  is_super_owner((select auth.uid()))
  or exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid()) and ur.tenant_id=notifications.tenant_id
      and ur.role='owner' and ur.company_id is null
  )
  or (company_id is not null and exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid()) and ur.tenant_id=notifications.tenant_id
      and ur.company_id=notifications.company_id and ur.role in ('owner','manager')
  ))
);

drop policy if exists company_scope_notifications_update on public.notifications;
create policy company_scope_notifications_update on public.notifications
as restrictive for update to authenticated
using (
  is_super_owner((select auth.uid()))
  or exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid()) and ur.tenant_id=notifications.tenant_id
      and ur.role='owner' and ur.company_id is null
  )
  or (company_id is not null and exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid()) and ur.tenant_id=notifications.tenant_id
      and ur.company_id=notifications.company_id and ur.role in ('owner','manager')
  ))
)
with check (
  is_super_owner((select auth.uid()))
  or exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid()) and ur.tenant_id=notifications.tenant_id
      and ur.role='owner' and ur.company_id is null
  )
  or (company_id is not null and exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid()) and ur.tenant_id=notifications.tenant_id
      and ur.company_id=notifications.company_id and ur.role in ('owner','manager')
  ))
);

drop policy if exists company_scope_notifications_delete on public.notifications;
create policy company_scope_notifications_delete on public.notifications
as restrictive for delete to authenticated
using (
  is_super_owner((select auth.uid()))
  or exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid()) and ur.tenant_id=notifications.tenant_id
      and ur.role='owner' and ur.company_id is null
  )
  or (company_id is not null and exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid()) and ur.tenant_id=notifications.tenant_id
      and ur.company_id=notifications.company_id and ur.role in ('owner','manager')
  ))
);

-- Marketing campaigns are company-scoped; NULL company_id is a tenant-wide campaign.
create or replace function private.enforce_marketing_campaign_company_scope()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, private, pg_temp
as $function$
declare
  v_uid uuid := auth.uid();
  v_is_super boolean;
  v_is_tenant_owner boolean;
  v_company_count integer;
  v_actor_company uuid;
begin
  if v_uid is null then
    raise exception 'Authentication required' using errcode='42501';
  end if;
  v_is_super := exists (select 1 from public.super_owners so where so.user_id=v_uid);

  if tg_op='INSERT' then
    if new.created_by is null then
      new.created_by := v_uid;
    elsif new.created_by is distinct from v_uid and not v_is_super then
      raise exception 'Campaign creator must be the authenticated user' using errcode='42501';
    end if;
  elsif new.created_by is distinct from old.created_by and not v_is_super then
    raise exception 'Campaign creator is immutable' using errcode='42501';
  end if;

  v_is_tenant_owner := exists (
    select 1 from public.user_roles ur
    where ur.user_id=v_uid and ur.tenant_id=new.tenant_id
      and ur.role='owner' and ur.company_id is null
  );
  select count(distinct ur.company_id), min(ur.company_id::text)::uuid
    into v_company_count, v_actor_company
  from public.user_roles ur
  where ur.user_id=v_uid and ur.tenant_id=new.tenant_id
    and ur.role in ('owner','manager') and ur.company_id is not null;

  if not v_is_super and not v_is_tenant_owner then
    if new.company_id is null then
      if v_company_count <> 1 then
        raise exception 'Select a company for this campaign' using errcode='42501';
      end if;
      new.company_id := v_actor_company;
    end if;
    if not exists (
      select 1 from public.user_roles ur
      where ur.user_id=v_uid and ur.tenant_id=new.tenant_id
        and ur.company_id=new.company_id and ur.role in ('owner','manager')
    ) then
      raise exception 'You cannot manage campaigns for another company' using errcode='42501';
    end if;
  end if;

  if new.company_id is not null and not exists (
    select 1 from public.companies c
    where c.id=new.company_id and c.tenant_id=new.tenant_id
  ) then
    raise exception 'Campaign company must belong to the same tenant' using errcode='23514';
  end if;
  return new;
end;
$function$;
revoke all on function private.enforce_marketing_campaign_company_scope() from public, anon, authenticated;
grant execute on function private.enforce_marketing_campaign_company_scope() to authenticated, service_role;

drop trigger if exists marketing_campaigns_enforce_company_scope on public.marketing_campaigns;
create trigger marketing_campaigns_enforce_company_scope
before insert or update of tenant_id, company_id, created_by
on public.marketing_campaigns
for each row execute function private.enforce_marketing_campaign_company_scope();

drop policy if exists "Tenant admins manage marketing campaigns" on public.marketing_campaigns;
create policy "Tenant admins insert marketing campaigns" on public.marketing_campaigns
for insert to authenticated
with check (private.is_tenant_admin((select auth.uid()), tenant_id) or is_super_owner((select auth.uid())));
create policy "Tenant admins update marketing campaigns" on public.marketing_campaigns
for update to authenticated
using (private.is_tenant_admin((select auth.uid()), tenant_id) or is_super_owner((select auth.uid())))
with check (private.is_tenant_admin((select auth.uid()), tenant_id) or is_super_owner((select auth.uid())));
create policy "Tenant admins delete marketing campaigns" on public.marketing_campaigns
for delete to authenticated
using (private.is_tenant_admin((select auth.uid()), tenant_id) or is_super_owner((select auth.uid())));

drop policy if exists company_scope_marketing_campaigns_select on public.marketing_campaigns;
create policy company_scope_marketing_campaigns_select on public.marketing_campaigns
as restrictive for select to authenticated
using (
  company_id is null
  or is_super_owner((select auth.uid()))
  or exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid()) and ur.tenant_id=marketing_campaigns.tenant_id
      and ur.role='owner' and ur.company_id is null
  )
  or exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid()) and ur.tenant_id=marketing_campaigns.tenant_id
      and ur.company_id=marketing_campaigns.company_id
  )
);

drop policy if exists company_scope_marketing_campaigns_insert on public.marketing_campaigns;
create policy company_scope_marketing_campaigns_insert on public.marketing_campaigns
as restrictive for insert to authenticated
with check (
  is_super_owner((select auth.uid()))
  or exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid()) and ur.tenant_id=marketing_campaigns.tenant_id
      and ur.role='owner' and ur.company_id is null
  )
  or (company_id is not null and exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid()) and ur.tenant_id=marketing_campaigns.tenant_id
      and ur.company_id=marketing_campaigns.company_id and ur.role in ('owner','manager')
  ))
);

drop policy if exists company_scope_marketing_campaigns_update on public.marketing_campaigns;
create policy company_scope_marketing_campaigns_update on public.marketing_campaigns
as restrictive for update to authenticated
using (
  is_super_owner((select auth.uid()))
  or exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid()) and ur.tenant_id=marketing_campaigns.tenant_id
      and ur.role='owner' and ur.company_id is null
  )
  or (company_id is not null and exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid()) and ur.tenant_id=marketing_campaigns.tenant_id
      and ur.company_id=marketing_campaigns.company_id and ur.role in ('owner','manager')
  ))
)
with check (
  is_super_owner((select auth.uid()))
  or exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid()) and ur.tenant_id=marketing_campaigns.tenant_id
      and ur.role='owner' and ur.company_id is null
  )
  or (company_id is not null and exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid()) and ur.tenant_id=marketing_campaigns.tenant_id
      and ur.company_id=marketing_campaigns.company_id and ur.role in ('owner','manager')
  ))
);

drop policy if exists company_scope_marketing_campaigns_delete on public.marketing_campaigns;
create policy company_scope_marketing_campaigns_delete on public.marketing_campaigns
as restrictive for delete to authenticated
using (
  is_super_owner((select auth.uid()))
  or exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid()) and ur.tenant_id=marketing_campaigns.tenant_id
      and ur.role='owner' and ur.company_id is null
  )
  or (company_id is not null and exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid()) and ur.tenant_id=marketing_campaigns.tenant_id
      and ur.company_id=marketing_campaigns.company_id and ur.role in ('owner','manager')
  ))
);

commit;
-- =====================================================================

-- SOURCE MIGRATION: 20261119000006_company_scope_marketing_notifications.sql

-- Enforce company boundaries for marketing campaigns and notifications.
-- Also make tenant owners company-wide for branch access while keeping company managers scoped.
begin;

alter table public.marketing_campaigns
  add column if not exists company_id uuid;
alter table public.notifications
  add column if not exists company_id uuid;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname='marketing_campaigns_company_id_fkey'
      and conrelid='public.marketing_campaigns'::regclass
  ) then
    alter table public.marketing_campaigns
      add constraint marketing_campaigns_company_id_fkey
      foreign key (company_id) references public.companies(id) on delete restrict;
  end if;
  if not exists (
    select 1 from pg_constraint
    where conname='notifications_company_id_fkey'
      and conrelid='public.notifications'::regclass
  ) then
    alter table public.notifications
      add constraint notifications_company_id_fkey
      foreign key (company_id) references public.companies(id) on delete restrict;
  end if;
end $$;

create index if not exists marketing_campaigns_tenant_company_status_idx
  on public.marketing_campaigns(tenant_id, company_id, status, sort_order, created_at desc);
create index if not exists notifications_tenant_company_created_idx
  on public.notifications(tenant_id, company_id, created_at desc)
  where company_id is not null;
create index if not exists marketing_campaigns_company_id_idx
  on public.marketing_campaigns(company_id)
  where company_id is not null;
create index if not exists notifications_company_id_idx
  on public.notifications(company_id)
  where company_id is not null;

-- Backfill only unambiguous historical ownership into the new scope columns.
-- Financial, HR, notification content, and campaign content are not rewritten.
with creator_company as (
  select ur.user_id, ur.tenant_id, min(ur.company_id::text)::uuid as company_id
  from public.user_roles ur
  where ur.company_id is not null and ur.role in ('owner','manager')
    and not exists (
      select 1 from public.user_roles owner_role
      where owner_role.user_id=ur.user_id and owner_role.tenant_id=ur.tenant_id
        and owner_role.role='owner' and owner_role.company_id is null
    )
  group by ur.user_id, ur.tenant_id
  having count(distinct ur.company_id)=1
)
update public.marketing_campaigns mc
set company_id=cc.company_id
from creator_company cc
where mc.company_id is null and mc.created_by=cc.user_id and mc.tenant_id=cc.tenant_id;

update public.notifications n
set company_id=b.company_id
from public.branches b
where n.company_id is null and n.audience_type='branch'
  and n.audience_id=b.id and n.tenant_id=b.tenant_id and b.company_id is not null;

update public.notifications n
set company_id=d.company_id
from public.departments d
where n.company_id is null and n.audience_type='department'
  and n.audience_id=d.id and n.tenant_id=d.tenant_id and d.company_id is not null;

with target_company as (
  select ur.user_id, ur.tenant_id, min(ur.company_id::text)::uuid as company_id
  from public.user_roles ur
  where ur.company_id is not null
  group by ur.user_id, ur.tenant_id
  having count(distinct ur.company_id)=1
)
update public.notifications n
set company_id=tc.company_id
from target_company tc
where n.company_id is null and n.audience_type='user'
  and n.audience_id=tc.user_id and n.tenant_id=tc.tenant_id;

with creator_company as (
  select ur.user_id, ur.tenant_id, min(ur.company_id::text)::uuid as company_id
  from public.user_roles ur
  where ur.company_id is not null and ur.role in ('owner','manager')
    and not exists (
      select 1 from public.user_roles owner_role
      where owner_role.user_id=ur.user_id and owner_role.tenant_id=ur.tenant_id
        and owner_role.role='owner' and owner_role.company_id is null
    )
  group by ur.user_id, ur.tenant_id
  having count(distinct ur.company_id)=1
)
update public.notifications n
set company_id=cc.company_id
from creator_company cc
where n.company_id is null and n.audience_type in ('all','owner','manager')
  and n.created_by=cc.user_id and n.tenant_id=cc.tenant_id;

-- A tenant owner with no company assignment can access all companies in the tenant.
-- Company managers and accountants remain limited to their assigned company.
create or replace function private.can_access_branch(_user_id uuid, _tenant_id uuid, _branch_id uuid)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, private, pg_temp
as $function$
  select
    (select auth.uid()) is not null
    and _user_id = (select auth.uid())
    and (
    exists (select 1 from public.super_owners so where so.user_id = _user_id)
    or exists (
      select 1
      from public.user_roles ur
      join public.branches b on b.id = _branch_id and b.tenant_id = _tenant_id
      where ur.user_id = _user_id
        and ur.tenant_id = _tenant_id
        and (
          (ur.role = 'owner' and ur.company_id is null)
          or (ur.role in ('owner','manager','accountant')
              and ur.company_id is not null and ur.company_id = b.company_id)
          or (ur.branch_id = _branch_id
              and (ur.company_id is null or ur.company_id = b.company_id))
        )
    )
    );
$function$;
revoke all on function private.can_access_branch(uuid,uuid,uuid) from public, anon;
grant execute on function private.can_access_branch(uuid,uuid,uuid) to authenticated, service_role;

-- Tenant owners and the platform owner can see creator-owned records across companies;
-- company managers can see only records created within their assigned company.
create or replace function private.is_company_member(_tenant_id uuid, _company_id uuid)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, private, pg_temp
as $function$
  select (select auth.uid()) is not null
    and _company_id is not null
    and (
      exists (select 1 from public.super_owners so where so.user_id=(select auth.uid()))
      or exists (
        select 1 from public.user_roles ur
        where ur.user_id=(select auth.uid()) and ur.tenant_id=_tenant_id
          and ur.company_id=_company_id
      )
      or exists (
        select 1 from public.user_roles ur
        where ur.user_id=(select auth.uid()) and ur.tenant_id=_tenant_id
          and ur.role='owner' and ur.company_id is null
      )
    );
$function$;
revoke all on function private.is_company_member(uuid,uuid) from public, anon;
grant execute on function private.is_company_member(uuid,uuid) to authenticated, service_role;

create or replace function private.can_access_creator_company(_tenant_id uuid, _creator_id uuid)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, private, pg_temp
as $function$
  select (select auth.uid()) is not null
    and _creator_id is not null
    and (
      exists (select 1 from public.super_owners so where so.user_id=(select auth.uid()))
      or exists (
        select 1 from public.user_roles owner_role
        where owner_role.user_id=(select auth.uid()) and owner_role.tenant_id=_tenant_id
          and owner_role.role='owner' and owner_role.company_id is null
      )
      or exists (
        select 1
        from public.user_roles viewer
        join public.user_roles creator
          on creator.tenant_id=viewer.tenant_id
         and creator.company_id=viewer.company_id
        where viewer.user_id=(select auth.uid())
          and viewer.tenant_id=_tenant_id
          and viewer.company_id is not null
          and creator.user_id=_creator_id
      )
    );
$function$;
revoke all on function private.can_access_creator_company(uuid,uuid) from public, anon;
grant execute on function private.can_access_creator_company(uuid,uuid) to authenticated, service_role;

-- Tenant owners can manage branches across their tenant; company managers remain scoped.
drop policy if exists company_scope_branches_insert on public.branches;
create policy company_scope_branches_insert on public.branches
as restrictive for insert to authenticated
with check (
  is_super_owner((select auth.uid()))
  or exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid()) and ur.tenant_id=branches.tenant_id
      and ur.role='owner' and ur.company_id is null
  )
  or exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid()) and ur.tenant_id=branches.tenant_id
      and ur.company_id=branches.company_id and ur.role in ('owner','manager')
  )
);

drop policy if exists company_scope_branches_update on public.branches;
create policy company_scope_branches_update on public.branches
as restrictive for update to authenticated
using (private.can_access_branch((select auth.uid()), tenant_id, id))
with check (
  is_super_owner((select auth.uid()))
  or exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid()) and ur.tenant_id=branches.tenant_id
      and ur.role='owner' and ur.company_id is null
  )
  or exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid()) and ur.tenant_id=branches.tenant_id
      and ur.company_id=branches.company_id and ur.role in ('owner','manager')
  )
);

-- Infer and validate the company of every new notification. Existing NULL company_id
-- notifications remain tenant-wide unless their branch/department audience identifies a company.
create or replace function private.enforce_notification_company_scope()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, private, pg_temp
as $function$
declare
  v_uid uuid := auth.uid();
  v_is_super boolean;
  v_is_tenant_owner boolean;
  v_company_count integer;
  v_actor_company uuid;
  v_target_company uuid;
begin
  if v_uid is null then
    raise exception 'Authentication required' using errcode='42501';
  end if;

  v_is_super := exists (select 1 from public.super_owners so where so.user_id=v_uid);

  if tg_op='INSERT' then
    if new.created_by is null then
      new.created_by := v_uid;
    elsif new.created_by is distinct from v_uid and not v_is_super then
      raise exception 'Notification creator must be the authenticated user' using errcode='42501';
    end if;
  elsif new.created_by is distinct from old.created_by and not v_is_super then
    raise exception 'Notification creator is immutable' using errcode='42501';
  end if;

  if new.tenant_id is null then
    if not v_is_super then
      raise exception 'Only the platform owner can create global notifications' using errcode='42501';
    end if;
    return new;
  end if;

  v_is_tenant_owner := exists (
    select 1 from public.user_roles ur
    where ur.user_id=v_uid and ur.tenant_id=new.tenant_id
      and ur.role='owner' and ur.company_id is null
  );

  select count(distinct ur.company_id), min(ur.company_id::text)::uuid
    into v_company_count, v_actor_company
  from public.user_roles ur
  where ur.user_id=v_uid and ur.tenant_id=new.tenant_id
    and ur.role in ('owner','manager') and ur.company_id is not null;

  if not v_is_super and not v_is_tenant_owner then
    if new.company_id is null then
      if v_company_count <> 1 then
        raise exception 'Select a company for this notification' using errcode='42501';
      end if;
      new.company_id := v_actor_company;
    end if;
    if not exists (
      select 1 from public.user_roles ur
      where ur.user_id=v_uid and ur.tenant_id=new.tenant_id
        and ur.company_id=new.company_id and ur.role in ('owner','manager')
    ) then
      raise exception 'You cannot create notifications for another company' using errcode='42501';
    end if;
  end if;

  if new.company_id is not null and not exists (
    select 1 from public.companies c
    where c.id=new.company_id and c.tenant_id=new.tenant_id
  ) then
    raise exception 'Notification company must belong to the same tenant' using errcode='23514';
  end if;

  if new.audience_type='branch' then
    if new.audience_id is null then
      raise exception 'Branch audience requires an audience_id' using errcode='22023';
    end if;
    select b.company_id into v_target_company
    from public.branches b
    where b.id=new.audience_id and b.tenant_id=new.tenant_id;
    if not found then
      raise exception 'Notification branch audience was not found in this tenant' using errcode='23503';
    end if;
    if new.company_id is null then
      new.company_id := v_target_company;
    elsif new.company_id is distinct from v_target_company then
      raise exception 'Notification branch audience belongs to another company' using errcode='42501';
    end if;
  elsif new.audience_type='department' then
    if new.audience_id is null then
      raise exception 'Department audience requires an audience_id' using errcode='22023';
    end if;
    select d.company_id into v_target_company
    from public.departments d
    where d.id=new.audience_id and d.tenant_id=new.tenant_id;
    if not found then
      raise exception 'Notification department audience was not found in this tenant' using errcode='23503';
    end if;
    if new.company_id is null then
      new.company_id := v_target_company;
    elsif new.company_id is distinct from v_target_company then
      raise exception 'Notification department audience belongs to another company' using errcode='42501';
    end if;
  elsif new.audience_type='user' then
    if new.audience_id is null then
      raise exception 'User audience requires an audience_id' using errcode='22023';
    end if;
    if new.company_id is not null and not exists (
      select 1 from public.user_roles ur
      where ur.user_id=new.audience_id and ur.tenant_id=new.tenant_id
        and ur.company_id=new.company_id
    ) then
      raise exception 'Notification user audience belongs to another company' using errcode='42501';
    elsif new.company_id is null and not exists (
      select 1 from public.user_roles ur
      where ur.user_id=new.audience_id and ur.tenant_id=new.tenant_id
    ) and not exists (
      select 1 from public.super_owners so where so.user_id=new.audience_id
    ) then
      raise exception 'Notification user audience is not a member of this tenant' using errcode='23503';
    end if;
  end if;

  return new;
end;
$function$;
revoke all on function private.enforce_notification_company_scope() from public, anon, authenticated;
grant execute on function private.enforce_notification_company_scope() to authenticated, service_role;

drop trigger if exists notifications_enforce_company_scope on public.notifications;
create trigger notifications_enforce_company_scope
before insert or update of tenant_id, company_id, audience_type, audience_id, created_by
on public.notifications
for each row execute function private.enforce_notification_company_scope();

-- Company managers may create/edit notifications only for their company.
-- Tenant owners and the platform owner retain broader management.
drop policy if exists notifications_admin_write on public.notifications;
drop policy if exists notifications_admin_insert on public.notifications;
drop policy if exists notifications_admin_update on public.notifications;
drop policy if exists notifications_admin_delete on public.notifications;

create policy notifications_admin_insert on public.notifications
for insert to authenticated
with check (
  is_super_owner((select auth.uid()))
  or private.user_has_role_in_tenant((select auth.uid()), tenant_id, array['owner','manager'])
);
create policy notifications_admin_update on public.notifications
for update to authenticated
using (
  is_super_owner((select auth.uid()))
  or private.user_has_role_in_tenant((select auth.uid()), tenant_id, array['owner','manager'])
)
with check (
  is_super_owner((select auth.uid()))
  or private.user_has_role_in_tenant((select auth.uid()), tenant_id, array['owner','manager'])
);
create policy notifications_admin_delete on public.notifications
for delete to authenticated
using (
  is_super_owner((select auth.uid()))
  or private.user_has_role_in_tenant((select auth.uid()), tenant_id, array['owner','manager'])
);

drop policy if exists notifications_read on public.notifications;
create policy notifications_read on public.notifications
for select to authenticated
using (
  is_super_owner((select auth.uid()))
  or (
    tenant_id is not null
    and private.is_tenant_member((select auth.uid()), tenant_id)
    and (
      company_id is null
      or exists (
        select 1 from public.user_roles ur
        where ur.user_id=(select auth.uid()) and ur.tenant_id=notifications.tenant_id
          and ur.role='owner' and ur.company_id is null
      )
      or exists (
        select 1 from public.user_roles ur
        where ur.user_id=(select auth.uid()) and ur.tenant_id=notifications.tenant_id
          and ur.company_id=notifications.company_id
      )
    )
    and (
      audience_type='all'
      or (audience_type in ('owner','manager')
          and private.user_has_role_in_tenant((select auth.uid()), tenant_id, array[audience_type]))
      or (audience_type='user' and audience_id=(select auth.uid()))
      or (audience_type='branch' and exists (
        select 1 from public.branches b
        where b.id=notifications.audience_id and b.tenant_id=notifications.tenant_id
          and private.can_access_branch((select auth.uid()), notifications.tenant_id, b.id)
      ))
      or (audience_type='department' and exists (
        select 1 from public.departments d
        where d.id=notifications.audience_id and d.tenant_id=notifications.tenant_id
          and (
            exists (
              select 1 from public.user_roles ur
              where ur.user_id=(select auth.uid()) and ur.tenant_id=notifications.tenant_id
                and ur.department_id=d.id
                and (ur.company_id is null or ur.company_id=d.company_id)
            )
            or exists (
              select 1 from public.user_roles ur
              where ur.user_id=(select auth.uid()) and ur.tenant_id=notifications.tenant_id
                and (
                  (ur.role in ('owner','manager') and ur.company_id is not null and ur.company_id=d.company_id)
                  or (ur.role='owner' and ur.company_id is null)
                )
            )
          )
      ))
    )
  )
);

drop policy if exists company_scope_notifications_select on public.notifications;
create policy company_scope_notifications_select on public.notifications
as restrictive for select to authenticated
using (
  is_super_owner((select auth.uid()))
  or exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid()) and ur.tenant_id=notifications.tenant_id
      and ur.role='owner' and ur.company_id is null
  )
  or (company_id is not null and exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid()) and ur.tenant_id=notifications.tenant_id
      and ur.company_id=notifications.company_id
  ))
  or (company_id is null and (
    (audience_type='branch' and exists (
      select 1 from public.branches b
      where b.id=notifications.audience_id and b.tenant_id=notifications.tenant_id
        and private.can_access_branch((select auth.uid()), notifications.tenant_id, b.id)
    ))
    or (audience_type='department' and exists (
      select 1 from public.departments d
      join public.user_roles ur on ur.user_id=(select auth.uid())
        and ur.tenant_id=notifications.tenant_id
      where d.id=notifications.audience_id and d.tenant_id=notifications.tenant_id
        and (
          (ur.department_id=d.id and (ur.company_id is null or ur.company_id=d.company_id))
          or (ur.role in ('owner','manager') and ur.company_id is not null and ur.company_id=d.company_id)
        )
    ))
    or (audience_type='user' and audience_id=(select auth.uid()))
    or (audience_type in ('all','owner','manager') and (
      notifications.created_by is null
      or exists (select 1 from public.super_owners so where so.user_id=notifications.created_by)
      or exists (
        select 1 from public.user_roles creator_role
        where creator_role.user_id=notifications.created_by
          and creator_role.tenant_id=notifications.tenant_id
          and creator_role.role='owner' and creator_role.company_id is null
      )
    ))
  ))
);

drop policy if exists company_scope_notifications_insert on public.notifications;
create policy company_scope_notifications_insert on public.notifications
as restrictive for insert to authenticated
with check (
  is_super_owner((select auth.uid()))
  or exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid()) and ur.tenant_id=notifications.tenant_id
      and ur.role='owner' and ur.company_id is null
  )
  or (company_id is not null and exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid()) and ur.tenant_id=notifications.tenant_id
      and ur.company_id=notifications.company_id and ur.role in ('owner','manager')
      and has_permission((select auth.uid()), notifications.tenant_id, 'notifications.manage')
  ))
);

drop policy if exists company_scope_notifications_update on public.notifications;
create policy company_scope_notifications_update on public.notifications
as restrictive for update to authenticated
using (
  is_super_owner((select auth.uid()))
  or exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid()) and ur.tenant_id=notifications.tenant_id
      and ur.role='owner' and ur.company_id is null
  )
  or (company_id is not null and exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid()) and ur.tenant_id=notifications.tenant_id
      and ur.company_id=notifications.company_id and ur.role in ('owner','manager')
      and has_permission((select auth.uid()), notifications.tenant_id, 'notifications.manage')
  ))
)
with check (
  is_super_owner((select auth.uid()))
  or exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid()) and ur.tenant_id=notifications.tenant_id
      and ur.role='owner' and ur.company_id is null
  )
  or (company_id is not null and exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid()) and ur.tenant_id=notifications.tenant_id
      and ur.company_id=notifications.company_id and ur.role in ('owner','manager')
      and has_permission((select auth.uid()), notifications.tenant_id, 'notifications.manage')
  ))
);

drop policy if exists company_scope_notifications_delete on public.notifications;
create policy company_scope_notifications_delete on public.notifications
as restrictive for delete to authenticated
using (
  is_super_owner((select auth.uid()))
  or exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid()) and ur.tenant_id=notifications.tenant_id
      and ur.role='owner' and ur.company_id is null
  )
  or (company_id is not null and exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid()) and ur.tenant_id=notifications.tenant_id
      and ur.company_id=notifications.company_id and ur.role in ('owner','manager')
      and has_permission((select auth.uid()), notifications.tenant_id, 'notifications.manage')
  ))
);

-- Marketing campaigns are company-scoped; NULL company_id is a tenant-wide campaign.
create or replace function private.enforce_marketing_campaign_company_scope()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, private, pg_temp
as $function$
declare
  v_uid uuid := auth.uid();
  v_is_super boolean;
  v_is_tenant_owner boolean;
  v_company_count integer;
  v_actor_company uuid;
begin
  if v_uid is null then
    raise exception 'Authentication required' using errcode='42501';
  end if;
  v_is_super := exists (select 1 from public.super_owners so where so.user_id=v_uid);

  if tg_op='INSERT' then
    if new.created_by is null then
      new.created_by := v_uid;
    elsif new.created_by is distinct from v_uid and not v_is_super then
      raise exception 'Campaign creator must be the authenticated user' using errcode='42501';
    end if;
  elsif new.created_by is distinct from old.created_by and not v_is_super then
    raise exception 'Campaign creator is immutable' using errcode='42501';
  end if;

  v_is_tenant_owner := exists (
    select 1 from public.user_roles ur
    where ur.user_id=v_uid and ur.tenant_id=new.tenant_id
      and ur.role='owner' and ur.company_id is null
  );
  select count(distinct ur.company_id), min(ur.company_id::text)::uuid
    into v_company_count, v_actor_company
  from public.user_roles ur
  where ur.user_id=v_uid and ur.tenant_id=new.tenant_id
    and ur.role in ('owner','manager') and ur.company_id is not null;

  if not v_is_super and not v_is_tenant_owner then
    if new.company_id is null then
      if v_company_count <> 1 then
        raise exception 'Select a company for this campaign' using errcode='42501';
      end if;
      new.company_id := v_actor_company;
    end if;
    if not exists (
      select 1 from public.user_roles ur
      where ur.user_id=v_uid and ur.tenant_id=new.tenant_id
        and ur.company_id=new.company_id and ur.role in ('owner','manager')
    ) then
      raise exception 'You cannot manage campaigns for another company' using errcode='42501';
    end if;
  end if;

  if new.company_id is not null and not exists (
    select 1 from public.companies c
    where c.id=new.company_id and c.tenant_id=new.tenant_id
  ) then
    raise exception 'Campaign company must belong to the same tenant' using errcode='23514';
  end if;
  return new;
end;
$function$;
revoke all on function private.enforce_marketing_campaign_company_scope() from public, anon, authenticated;
grant execute on function private.enforce_marketing_campaign_company_scope() to authenticated, service_role;

drop trigger if exists marketing_campaigns_enforce_company_scope on public.marketing_campaigns;
create trigger marketing_campaigns_enforce_company_scope
before insert or update of tenant_id, company_id, created_by
on public.marketing_campaigns
for each row execute function private.enforce_marketing_campaign_company_scope();

drop policy if exists "Tenant admins manage marketing campaigns" on public.marketing_campaigns;
create policy "Tenant admins insert marketing campaigns" on public.marketing_campaigns
for insert to authenticated
with check (private.is_tenant_admin((select auth.uid()), tenant_id) or is_super_owner((select auth.uid())));
create policy "Tenant admins update marketing campaigns" on public.marketing_campaigns
for update to authenticated
using (private.is_tenant_admin((select auth.uid()), tenant_id) or is_super_owner((select auth.uid())))
with check (private.is_tenant_admin((select auth.uid()), tenant_id) or is_super_owner((select auth.uid())));
create policy "Tenant admins delete marketing campaigns" on public.marketing_campaigns
for delete to authenticated
using (private.is_tenant_admin((select auth.uid()), tenant_id) or is_super_owner((select auth.uid())));

drop policy if exists company_scope_marketing_campaigns_select on public.marketing_campaigns;
create policy company_scope_marketing_campaigns_select on public.marketing_campaigns
as restrictive for select to authenticated
using (
  is_super_owner((select auth.uid()))
  or exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid()) and ur.tenant_id=marketing_campaigns.tenant_id
      and ur.role='owner' and ur.company_id is null
  )
  or (company_id is not null and (
    exists (
      select 1 from public.user_roles ur
      where ur.user_id=(select auth.uid()) and ur.tenant_id=marketing_campaigns.tenant_id
        and ur.company_id=marketing_campaigns.company_id
    )
    or exists (
      select 1 from public.user_roles ur
      join public.branches b on b.id=ur.branch_id and b.tenant_id=ur.tenant_id
      where ur.user_id=(select auth.uid()) and ur.tenant_id=marketing_campaigns.tenant_id
        and b.company_id=marketing_campaigns.company_id
        and (ur.company_id is null or ur.company_id=b.company_id)
    )
    or exists (
      select 1 from public.user_roles ur
      join public.departments d on d.id=ur.department_id and d.tenant_id=ur.tenant_id
      where ur.user_id=(select auth.uid()) and ur.tenant_id=marketing_campaigns.tenant_id
        and d.company_id=marketing_campaigns.company_id
        and (ur.company_id is null or ur.company_id=d.company_id)
    )
  ))
  or (company_id is null and (
    marketing_campaigns.created_by is null
    or exists (
      select 1 from public.super_owners so
      where so.user_id=marketing_campaigns.created_by
    )
    or exists (
      select 1 from public.user_roles creator_role
      where creator_role.user_id=marketing_campaigns.created_by
        and creator_role.tenant_id=marketing_campaigns.tenant_id
        and creator_role.role='owner' and creator_role.company_id is null
    )
  ))
);

drop policy if exists company_scope_marketing_campaigns_insert on public.marketing_campaigns;
create policy company_scope_marketing_campaigns_insert on public.marketing_campaigns
as restrictive for insert to authenticated
with check (
  is_super_owner((select auth.uid()))
  or exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid()) and ur.tenant_id=marketing_campaigns.tenant_id
      and ur.role='owner' and ur.company_id is null
  )
  or (company_id is not null and exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid()) and ur.tenant_id=marketing_campaigns.tenant_id
      and ur.company_id=marketing_campaigns.company_id and ur.role in ('owner','manager')
      and has_permission((select auth.uid()), marketing_campaigns.tenant_id, 'settings.manage')
  ))
);

drop policy if exists company_scope_marketing_campaigns_update on public.marketing_campaigns;
create policy company_scope_marketing_campaigns_update on public.marketing_campaigns
as restrictive for update to authenticated
using (
  is_super_owner((select auth.uid()))
  or exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid()) and ur.tenant_id=marketing_campaigns.tenant_id
      and ur.role='owner' and ur.company_id is null
  )
  or (company_id is not null and exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid()) and ur.tenant_id=marketing_campaigns.tenant_id
      and ur.company_id=marketing_campaigns.company_id and ur.role in ('owner','manager')
      and has_permission((select auth.uid()), marketing_campaigns.tenant_id, 'settings.manage')
  ))
)
with check (
  is_super_owner((select auth.uid()))
  or exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid()) and ur.tenant_id=marketing_campaigns.tenant_id
      and ur.role='owner' and ur.company_id is null
  )
  or (company_id is not null and exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid()) and ur.tenant_id=marketing_campaigns.tenant_id
      and ur.company_id=marketing_campaigns.company_id and ur.role in ('owner','manager')
      and has_permission((select auth.uid()), marketing_campaigns.tenant_id, 'settings.manage')
  ))
);

drop policy if exists company_scope_marketing_campaigns_delete on public.marketing_campaigns;
create policy company_scope_marketing_campaigns_delete on public.marketing_campaigns
as restrictive for delete to authenticated
using (
  is_super_owner((select auth.uid()))
  or exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid()) and ur.tenant_id=marketing_campaigns.tenant_id
      and ur.role='owner' and ur.company_id is null
  )
  or (company_id is not null and exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid()) and ur.tenant_id=marketing_campaigns.tenant_id
      and ur.company_id=marketing_campaigns.company_id and ur.role in ('owner','manager')
      and has_permission((select auth.uid()), marketing_campaigns.tenant_id, 'settings.manage')
  ))
);

commit;


-- =====================================================================

-- SOURCE MIGRATION: 20261119000007_user_role_company_scope.sql

-- Scope role assignments and permission overrides to the employee's company.
-- Tenant owners and the platform owner retain tenant-wide administration.
begin;

create or replace function private.can_access_creator_company(_tenant_id uuid, _creator_id uuid)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, private, pg_temp
as $function$
  select (select auth.uid()) is not null
    and _creator_id is not null
    and (
      exists (select 1 from public.super_owners so where so.user_id=(select auth.uid()))
      or exists (
        select 1 from public.user_roles owner_role
        where owner_role.user_id=(select auth.uid()) and owner_role.tenant_id=_tenant_id
          and owner_role.role='owner' and owner_role.company_id is null
      )
      or exists (
        select 1
        from public.user_roles viewer
        join public.profiles creator_profile
          on creator_profile.id=_creator_id and creator_profile.tenant_id=_tenant_id
        where viewer.user_id=(select auth.uid())
          and viewer.tenant_id=_tenant_id
          and viewer.company_id is not null
          and creator_profile.company_id=viewer.company_id
          and (creator_profile.branch_id is null
               or private.can_access_branch((select auth.uid()),_tenant_id,creator_profile.branch_id))
          and not exists (
            select 1 from public.user_roles conflicting_role
            left join public.branches conflicting_branch
              on conflicting_branch.id=conflicting_role.branch_id
             and conflicting_branch.tenant_id=conflicting_role.tenant_id
            where conflicting_role.user_id=_creator_id
              and conflicting_role.tenant_id=_tenant_id
              and (
                (conflicting_role.company_id is not null
                 and conflicting_role.company_id<>creator_profile.company_id)
                or (conflicting_role.company_id is not null
                    and conflicting_branch.company_id is not null
                    and conflicting_role.company_id<>conflicting_branch.company_id)
              )
          )
      )
      or exists (
        select 1
        from public.user_roles viewer
        join public.user_roles creator
          on creator.tenant_id=viewer.tenant_id
         and creator.company_id=viewer.company_id
        where viewer.user_id=(select auth.uid())
          and viewer.tenant_id=_tenant_id
          and viewer.company_id is not null
          and creator.user_id=_creator_id
          and not exists (
            select 1 from public.profiles p
            where p.id=_creator_id and p.tenant_id=_tenant_id
              and (p.company_id is not null or p.branch_id is not null)
          )
          and (
            select count(distinct coalesce(creator_scope.company_id,creator_branch.company_id))
            from public.user_roles creator_scope
            left join public.branches creator_branch
              on creator_branch.id=creator_scope.branch_id and creator_branch.tenant_id=creator_scope.tenant_id
            where creator_scope.user_id=_creator_id and creator_scope.tenant_id=_tenant_id
              and coalesce(creator_scope.company_id,creator_branch.company_id) is not null
          )=1
          and not exists (
            select 1
            from public.user_roles conflicting_role
            join public.branches conflicting_branch
              on conflicting_branch.id=conflicting_role.branch_id
             and conflicting_branch.tenant_id=conflicting_role.tenant_id
            where conflicting_role.user_id=_creator_id
              and conflicting_role.tenant_id=_tenant_id
              and conflicting_role.company_id is not null
              and conflicting_branch.company_id is not null
              and conflicting_role.company_id<>conflicting_branch.company_id
          )
          and not exists (
            select 1 from public.user_roles creator_owner
            where creator_owner.user_id=_creator_id and creator_owner.tenant_id=_tenant_id
              and creator_owner.role='owner' and creator_owner.company_id is null
          )
      )
    );
$function$;
revoke all on function private.can_access_creator_company(uuid,uuid) from public, anon;
grant execute on function private.can_access_creator_company(uuid,uuid) to authenticated, service_role;

create or replace function private.is_super_owner_target(_actor_id uuid,_target_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, private, pg_temp
as $function$
  select _actor_id=(select auth.uid())
    and exists (
      select 1 from public.super_owners so where so.user_id=_target_user_id
    );
$function$;
revoke all on function private.is_super_owner_target(uuid,uuid) from public, anon;
grant execute on function private.is_super_owner_target(uuid,uuid) to authenticated, service_role;

-- SECURITY DEFINER helpers avoid recursive RLS evaluation while checking
-- the actor's and target user's role assignments.
create or replace function private.is_tenant_owner_user(_user_id uuid,_tenant_id uuid)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, private, pg_temp
as $function$
  select _user_id=(select auth.uid())
    and exists (
      select 1 from public.user_roles ur
      where ur.user_id=_user_id and ur.tenant_id=_tenant_id
        and ur.role='owner' and ur.company_id is null
    );
$function$;
revoke all on function private.is_tenant_owner_user(uuid,uuid) from public, anon;
grant execute on function private.is_tenant_owner_user(uuid,uuid) to authenticated, service_role;

create or replace function private.can_view_user_role_row(
  _viewer_id uuid,_tenant_id uuid,_target_user_id uuid,
  _row_company_id uuid,_row_branch_id uuid
)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, private, pg_temp
as $function$
  select _viewer_id=(select auth.uid())
    and (
      _viewer_id=_target_user_id
      or public.is_super_owner(_viewer_id)
      or private.is_tenant_owner_user(_viewer_id,_tenant_id)
      or (
        _row_company_id is not null
        and exists (
          select 1 from public.user_roles viewer
          where viewer.user_id=_viewer_id and viewer.tenant_id=_tenant_id
            and viewer.company_id=_row_company_id
        )
        and exists (
          select 1 from public.profiles target_profile
          where target_profile.id=_target_user_id and target_profile.tenant_id=_tenant_id
            and (target_profile.company_id is null or target_profile.company_id=_row_company_id)
            and (target_profile.branch_id is null
                 or private.can_access_branch(_viewer_id,_tenant_id,target_profile.branch_id))
        )
        and not exists (
          select 1
          from public.user_roles conflicting_role
          left join public.branches conflicting_branch
            on conflicting_branch.id=conflicting_role.branch_id
           and conflicting_branch.tenant_id=conflicting_role.tenant_id
          where conflicting_role.user_id=_target_user_id
            and conflicting_role.tenant_id=_tenant_id
            and (
              (conflicting_role.company_id is not null
               and conflicting_role.company_id<>_row_company_id)
              or (conflicting_role.company_id is not null
                  and conflicting_branch.company_id is not null
                  and conflicting_role.company_id<>conflicting_branch.company_id)
            )
        )
        and (_row_branch_id is null or private.can_access_branch(_viewer_id,_tenant_id,_row_branch_id))
      )
      or (
        _row_company_id is null and _row_branch_id is not null
        and private.can_access_branch(_viewer_id,_tenant_id,_row_branch_id)
        and exists (
          select 1 from public.profiles target_profile
          where target_profile.id=_target_user_id and target_profile.tenant_id=_tenant_id
            and (target_profile.company_id is null or target_profile.company_id=(
              select b.company_id from public.branches b
              where b.id=_row_branch_id and b.tenant_id=_tenant_id
            ))
            and (target_profile.branch_id is null
                 or private.can_access_branch(_viewer_id,_tenant_id,target_profile.branch_id))
        )
        and not exists (
          select 1
          from public.user_roles conflicting_role
          left join public.branches conflicting_branch
            on conflicting_branch.id=conflicting_role.branch_id
           and conflicting_branch.tenant_id=conflicting_role.tenant_id
          where conflicting_role.user_id=_target_user_id
            and conflicting_role.tenant_id=_tenant_id
            and conflicting_role.company_id is not null
            and conflicting_role.company_id is distinct from (
              select b.company_id from public.branches b
              where b.id=_row_branch_id and b.tenant_id=_tenant_id
            )
        )
      )
    );
$function$;
revoke all on function private.can_view_user_role_row(uuid,uuid,uuid,uuid,uuid) from public, anon;
grant execute on function private.can_view_user_role_row(uuid,uuid,uuid,uuid,uuid) to authenticated, service_role;

create or replace function private.can_manage_user_role_row(
  _actor_id uuid,_tenant_id uuid,_target_user_id uuid,
  _row_company_id uuid,_row_branch_id uuid,_row_role public.app_role
)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, private, pg_temp
as $function$
  select _actor_id=(select auth.uid())
    and not exists (
      select 1 from public.super_owners protected_super_owner
      where protected_super_owner.user_id=_target_user_id
    )
    and (
      public.is_super_owner(_actor_id)
      or (
        _row_role<>'owner'::public.app_role
        and private.is_tenant_owner_user(_actor_id,_tenant_id)
      )
      or (
        _row_role not in ('owner'::public.app_role,'manager'::public.app_role)
        and _row_company_id is not null
        and exists (
          select 1 from public.user_roles company_admin
          where company_admin.user_id=_actor_id
            and company_admin.tenant_id=_tenant_id
            and company_admin.role in ('owner','manager')
            and company_admin.company_id=_row_company_id
        )
        and public.has_permission(_actor_id,_tenant_id,'users.change_role')
        and (_row_branch_id is null or private.can_access_branch(_actor_id,_tenant_id,_row_branch_id))
        and exists (
          select 1 from public.profiles target_profile
          where target_profile.id=_target_user_id and target_profile.tenant_id=_tenant_id
            and (target_profile.company_id is null or target_profile.company_id=_row_company_id)
            and (target_profile.branch_id is null
                 or private.can_access_branch(_actor_id,_tenant_id,target_profile.branch_id))
        )
        and not exists (
          select 1
          from public.user_roles conflicting_role
          left join public.branches conflicting_branch
            on conflicting_branch.id=conflicting_role.branch_id
           and conflicting_branch.tenant_id=conflicting_role.tenant_id
          where conflicting_role.user_id=_target_user_id
            and conflicting_role.tenant_id=_tenant_id
            and (
              (conflicting_role.company_id is not null
               and conflicting_role.company_id<>_row_company_id)
              or (conflicting_role.company_id is not null
                  and conflicting_branch.company_id is not null
                  and conflicting_role.company_id<>conflicting_branch.company_id)
            )
        )
      )
    );
$function$;
revoke all on function private.can_manage_user_role_row(uuid,uuid,uuid,uuid,uuid,public.app_role) from public, anon;
grant execute on function private.can_manage_user_role_row(uuid,uuid,uuid,uuid,uuid,public.app_role) to authenticated, service_role;

-- Restrict each user_roles row by its own company/branch, not merely by whether
-- the target user has any membership in the viewer's company.
drop policy if exists company_scope_user_roles_select on public.user_roles;
create policy company_scope_user_roles_select on public.user_roles
as restrictive for select to authenticated
using (
  private.can_view_user_role_row(
    (select auth.uid()),tenant_id,user_id,company_id,branch_id
  )
);

drop policy if exists company_scope_user_roles_insert on public.user_roles;
create policy company_scope_user_roles_insert on public.user_roles
as restrictive for insert to authenticated
with check (
  private.can_manage_user_role_row(
    (select auth.uid()),tenant_id,user_id,company_id,branch_id,role
  )
  or (
    user_id=(select auth.uid()) and role='owner'
    and company_id is null and branch_id is null
    and not public.is_super_owner((select auth.uid()))
    and exists (
      select 1 from public.tenants t
      where t.id=user_roles.tenant_id and t.owner_id=(select auth.uid())
    )
  )
);

drop policy if exists company_scope_user_roles_update on public.user_roles;
create policy company_scope_user_roles_update on public.user_roles
as restrictive for update to authenticated
using (
  private.can_manage_user_role_row(
    (select auth.uid()),tenant_id,user_id,company_id,branch_id,role
  )
)
with check (
  private.can_manage_user_role_row(
    (select auth.uid()),tenant_id,user_id,company_id,branch_id,role
  )
);

drop policy if exists company_scope_user_roles_delete on public.user_roles;
create policy company_scope_user_roles_delete on public.user_roles
as restrictive for delete to authenticated
using (
  private.can_manage_user_role_row(
    (select auth.uid()),tenant_id,user_id,company_id,branch_id,role
  )
);

-- Custom role definitions are tenant-wide, so company-scoped owners/managers
-- must not change definitions that affect other companies.
drop policy if exists company_scope_custom_roles_insert on public.custom_roles;
create policy company_scope_custom_roles_insert on public.custom_roles
as restrictive for insert to authenticated
with check (
  is_super_owner((select auth.uid()))
  or private.is_tenant_owner_user((select auth.uid()),tenant_id)
);

drop policy if exists company_scope_custom_roles_update on public.custom_roles;
create policy company_scope_custom_roles_update on public.custom_roles
as restrictive for update to authenticated
using (
  is_super_owner((select auth.uid()))
  or private.is_tenant_owner_user((select auth.uid()),tenant_id)
)
with check (
  is_super_owner((select auth.uid()))
  or private.is_tenant_owner_user((select auth.uid()),tenant_id)
);

drop policy if exists company_scope_custom_roles_delete on public.custom_roles;
create policy company_scope_custom_roles_delete on public.custom_roles
as restrictive for delete to authenticated
using (
  is_super_owner((select auth.uid()))
  or private.is_tenant_owner_user((select auth.uid()),tenant_id)
);

-- The permissive UPO policies still require the relevant role/permission and hiring
-- relationship; these restrictive policies add the missing company boundary.
drop policy if exists company_scope_user_permission_overrides_insert on public.user_permission_overrides;
create policy company_scope_user_permission_overrides_insert on public.user_permission_overrides
as restrictive for insert to authenticated
with check (
  not private.is_super_owner_target((select auth.uid()),user_permission_overrides.user_id)
  and (
    is_super_owner((select auth.uid()))
    or private.can_access_creator_company(tenant_id,user_id)
  )
);

drop policy if exists company_scope_user_permission_overrides_update on public.user_permission_overrides;
create policy company_scope_user_permission_overrides_update on public.user_permission_overrides
as restrictive for update to authenticated
using (
  not private.is_super_owner_target((select auth.uid()),user_permission_overrides.user_id)
  and (
    is_super_owner((select auth.uid()))
    or private.can_access_creator_company(tenant_id,user_id)
  )
)
with check (
  not private.is_super_owner_target((select auth.uid()),user_permission_overrides.user_id)
  and (
    is_super_owner((select auth.uid()))
    or private.can_access_creator_company(tenant_id,user_id)
  )
);

drop policy if exists company_scope_user_permission_overrides_delete on public.user_permission_overrides;
create policy company_scope_user_permission_overrides_delete on public.user_permission_overrides
as restrictive for delete to authenticated
using (
  not private.is_super_owner_target((select auth.uid()),user_permission_overrides.user_id)
  and (
    is_super_owner((select auth.uid()))
    or private.can_access_creator_company(tenant_id,user_id)
  )
);

-- Protect the platform owner's profile from tenant/company administrators.
-- The platform owner may still update their own ordinary profile fields.
drop policy if exists protect_super_owner_profile_update on public.profiles;
create policy protect_super_owner_profile_update on public.profiles
as restrictive for update to authenticated
using (
  not private.is_super_owner_target((select auth.uid()),profiles.id)
  or profiles.id=(select auth.uid())
)
with check (
  not private.is_super_owner_target((select auth.uid()),profiles.id)
  or profiles.id=(select auth.uid())
);

drop policy if exists protect_super_owner_profile_delete on public.profiles;
create policy protect_super_owner_profile_delete on public.profiles
as restrictive for delete to authenticated
using (
  not private.is_super_owner_target((select auth.uid()),profiles.id)
);

-- Assign a custom role only within the actor's company unless the actor is the
-- tenant owner or platform owner. Preserve company_id on both role and profile.
create or replace function public.assign_custom_role_to_user(
  _user_id uuid, _tenant_id uuid, _custom_role_id uuid, _branch_id uuid, _actor_id uuid
)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public, private, pg_temp
as $function$
declare
  v_is_super boolean;
  v_is_tenant_owner boolean;
  v_actor_company_count integer;
  v_actor_company uuid;
  v_actor_company_wide boolean := false;
  v_profile_company uuid;
  v_profile_branch uuid;
  v_profile_hired_by uuid;
  v_target_company_count integer;
  v_target_company uuid;
  v_branch_company uuid;
  v_has_target_owner boolean;
  v_has_target_manager boolean;
begin
  if auth.uid() is null or _actor_id is distinct from auth.uid() then
    raise exception 'Authenticated actor mismatch' using errcode='42501';
  end if;
  if exists (select 1 from public.super_owners so where so.user_id=_user_id) then
    raise exception 'The platform Super Owner account is protected' using errcode='42501';
  end if;

  v_is_super := public.is_super_owner(auth.uid());
  v_is_tenant_owner := exists (
    select 1 from public.user_roles ur
    where ur.user_id=auth.uid() and ur.tenant_id=_tenant_id
      and ur.role='owner' and ur.company_id is null
  );

  if not v_is_super and not v_is_tenant_owner then
    select count(distinct coalesce(ur.company_id,b.company_id)),
           min(coalesce(ur.company_id,b.company_id)::text)::uuid
      into v_actor_company_count,v_actor_company
    from public.user_roles ur
    left join public.branches b on b.id=ur.branch_id and b.tenant_id=ur.tenant_id
    where ur.user_id=auth.uid() and ur.tenant_id=_tenant_id
      and ur.role in ('owner','manager')
      and coalesce(ur.company_id,b.company_id) is not null;
    if v_actor_company_count <> 1 then
      raise exception 'Actor must be assigned to exactly one company' using errcode='42501';
    end if;
    select exists (
      select 1 from public.user_roles actor_role
      where actor_role.user_id=auth.uid() and actor_role.tenant_id=_tenant_id
        and actor_role.company_id=v_actor_company
        and actor_role.role in ('owner','manager')
    ) into v_actor_company_wide;
  end if;

  if not public.has_permission(auth.uid(),_tenant_id,'roles.manage')
     or not public.has_permission(auth.uid(),_tenant_id,'users.change_role') then
    raise exception 'Permission denied: roles.manage' using errcode='42501';
  end if;
  if not exists (
    select 1 from public.custom_roles
    where id=_custom_role_id and tenant_id=_tenant_id
  ) then
    raise exception 'Custom role does not belong to this tenant' using errcode='23503';
  end if;

  select p.company_id,p.branch_id,p.hired_by
    into v_profile_company,v_profile_branch,v_profile_hired_by
  from public.profiles p
  where p.id=_user_id and p.tenant_id=_tenant_id
  for update;
  if not found then
    raise exception 'Target user does not belong to this tenant' using errcode='P0002';
  end if;

  perform 1 from public.user_roles ur
  where ur.user_id=_user_id and ur.tenant_id=_tenant_id
  for update;

  select coalesce(bool_or(ur.role='owner'),false),
         coalesce(bool_or(ur.role='manager'),false),
         count(distinct coalesce(ur.company_id,b.company_id)),
         min(coalesce(ur.company_id,b.company_id)::text)::uuid
    into v_has_target_owner,v_has_target_manager,v_target_company_count,v_target_company
  from public.user_roles ur
  left join public.branches b on b.id=ur.branch_id and b.tenant_id=ur.tenant_id
  where ur.user_id=_user_id and ur.tenant_id=_tenant_id
    and coalesce(ur.company_id,b.company_id) is not null;

  if v_has_target_owner then
    raise exception 'The tenant owner cannot be assigned a custom staff role' using errcode='42501';
  end if;
  if v_target_company_count>1 then
    raise exception 'Target user has conflicting company role assignments' using errcode='42501';
  end if;
  if v_profile_company is not null and v_target_company_count>0
     and v_target_company is distinct from v_profile_company then
    raise exception 'Target profile and role company assignments do not match' using errcode='42501';
  end if;

  v_target_company := coalesce(v_profile_company,v_target_company);
  if v_target_company is null and v_profile_branch is not null then
    select b.company_id into v_branch_company
    from public.branches b where b.id=v_profile_branch and b.tenant_id=_tenant_id;
    v_target_company := v_branch_company;
  end if;

  if _branch_id is not null then
    select b.company_id into v_branch_company
    from public.branches b
    where b.id=_branch_id and b.tenant_id=_tenant_id and b.is_active=true;
    if not found then
      raise exception 'Branch does not belong to the requested tenant or is inactive' using errcode='23503';
    end if;
    if v_target_company is not null and v_target_company is distinct from v_branch_company then
      raise exception 'Branch belongs to another company' using errcode='42501';
    end if;
    if v_target_company is null and not v_is_super and not v_is_tenant_owner
       and v_profile_hired_by is distinct from auth.uid() then
      raise exception 'You cannot assign an unowned user to another company' using errcode='42501';
    end if;
    v_target_company := v_branch_company;
  end if;

  if v_target_company is not null and not exists (
    select 1 from public.companies c
    where c.id=v_target_company and c.tenant_id=_tenant_id
  ) then
    raise exception 'Target company does not belong to this tenant' using errcode='23503';
  end if;

  -- Branch-only managers may administer only users and branches already assigned to them.
  if not v_is_super and not v_is_tenant_owner and not v_actor_company_wide then
    if v_profile_branch is null and not exists (
      select 1 from public.user_roles target_role
      where target_role.user_id=_user_id and target_role.tenant_id=_tenant_id
        and target_role.branch_id is not null
    ) then
      raise exception 'Branch-scoped manager cannot manage an unassigned company user' using errcode='42501';
    end if;
    if v_profile_branch is not null and not exists (
      select 1 from public.user_roles actor_role
      where actor_role.user_id=auth.uid() and actor_role.tenant_id=_tenant_id
        and actor_role.branch_id=v_profile_branch
        and (actor_role.company_id is null or actor_role.company_id=v_target_company)
    ) then
      raise exception 'Target profile branch is outside the actor branch scope' using errcode='42501';
    end if;
    if exists (
      select 1 from public.user_roles target_role
      where target_role.user_id=_user_id and target_role.tenant_id=_tenant_id
        and target_role.branch_id is not null
        and not exists (
          select 1 from public.user_roles actor_role
          where actor_role.user_id=auth.uid() and actor_role.tenant_id=_tenant_id
            and actor_role.branch_id=target_role.branch_id
            and (actor_role.company_id is null or actor_role.company_id=v_target_company)
        )
    ) then
      raise exception 'Target role branch is outside the actor branch scope' using errcode='42501';
    end if;
    if _branch_id is null or not exists (
      select 1 from public.user_roles actor_role
      where actor_role.user_id=auth.uid() and actor_role.tenant_id=_tenant_id
        and actor_role.branch_id=_branch_id
        and (actor_role.company_id is null or actor_role.company_id=v_target_company)
    ) then
      raise exception 'Branch-scoped manager may assign only to an assigned branch' using errcode='42501';
    end if;
  end if;
  if not v_is_super and not v_is_tenant_owner
     and v_target_company is distinct from v_actor_company then
    raise exception 'You cannot assign a custom role outside your company' using errcode='42501';
  end if;
  if v_has_target_manager and not v_is_super and not v_is_tenant_owner then
    raise exception 'Only the tenant owner can change a manager role' using errcode='42501';
  end if;

  delete from public.user_roles
  where user_id=_user_id and tenant_id=_tenant_id;

  insert into public.user_roles(user_id,tenant_id,role,branch_id,company_id,hired_by,custom_role_id)
  values(_user_id,_tenant_id,'waiter'::public.app_role,_branch_id,v_target_company,auth.uid(),_custom_role_id);

  update public.profiles
  set branch_id=_branch_id,company_id=coalesce(v_target_company,company_id)
  where id=_user_id and tenant_id=_tenant_id;
end;
$function$;
revoke all on function public.assign_custom_role_to_user(uuid,uuid,uuid,uuid,uuid) from public, anon;
grant execute on function public.assign_custom_role_to_user(uuid,uuid,uuid,uuid,uuid) to authenticated, service_role;

-- Replace a user's built-in role without losing company assignment or allowing
-- a company manager to operate on another company's staff.
create or replace function public.replace_user_role_in_tenant(
  _user_id uuid, _tenant_id uuid, _role public.app_role, _branch_id uuid, _actor_id uuid
)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public, private, pg_temp
as $function$
declare
  v_is_super boolean;
  v_is_tenant_owner boolean;
  v_actor_company_count integer;
  v_actor_company uuid;
  v_profile_company uuid;
  v_profile_branch uuid;
  v_profile_hired_by uuid;
  v_target_company_count integer;
  v_target_company uuid;
  v_branch_company uuid;
  v_has_target_owner boolean;
  v_has_target_manager boolean;
begin
  if _actor_id is null then
    raise exception 'Actor is required' using errcode='42501';
  end if;
  if exists (select 1 from public.super_owners so where so.user_id=_user_id) then
    raise exception 'The platform Super Owner account is protected' using errcode='42501';
  end if;
  v_is_super := public.is_super_owner(_actor_id);
  v_is_tenant_owner := exists (
    select 1 from public.user_roles ur
    where ur.user_id=_actor_id and ur.tenant_id=_tenant_id
      and ur.role='owner' and ur.company_id is null
  );

  if not v_is_super and not v_is_tenant_owner then
    select count(distinct coalesce(ur.company_id,b.company_id)),
           min(coalesce(ur.company_id,b.company_id)::text)::uuid
      into v_actor_company_count,v_actor_company
    from public.user_roles ur
    left join public.branches b on b.id=ur.branch_id and b.tenant_id=ur.tenant_id
    where ur.user_id=_actor_id and ur.tenant_id=_tenant_id
      and ur.role in ('owner','manager')
      and coalesce(ur.company_id,b.company_id) is not null;
    if v_actor_company_count <> 1 then
      raise exception 'Actor must be assigned to exactly one company' using errcode='42501';
    end if;
  end if;

  if not public.has_permission(_actor_id,_tenant_id,'users.change_role') then
    raise exception 'Permission denied: users.change_role' using errcode='42501';
  end if;
  if _role='owner'::public.app_role then
    raise exception 'The tenant owner role cannot be assigned through staff management' using errcode='42501';
  end if;
  if _role='manager'::public.app_role and not v_is_super and not v_is_tenant_owner then
    raise exception 'Only the tenant owner can assign a manager role' using errcode='42501';
  end if;

  select p.company_id,p.branch_id,p.hired_by
    into v_profile_company,v_profile_branch,v_profile_hired_by
  from public.profiles p
  where p.id=_user_id and p.tenant_id=_tenant_id
  for update;
  if not found then
    raise exception 'Target profile was not found in the requested tenant' using errcode='P0002';
  end if;

  perform 1 from public.user_roles ur
  where ur.user_id=_user_id and ur.tenant_id=_tenant_id
  for update;

  select coalesce(bool_or(ur.role='owner'),false),
         coalesce(bool_or(ur.role='manager'),false),
         count(distinct coalesce(ur.company_id,b.company_id)),
         min(coalesce(ur.company_id,b.company_id)::text)::uuid
    into v_has_target_owner,v_has_target_manager,v_target_company_count,v_target_company
  from public.user_roles ur
  left join public.branches b on b.id=ur.branch_id and b.tenant_id=ur.tenant_id
  where ur.user_id=_user_id and ur.tenant_id=_tenant_id
    and coalesce(ur.company_id,b.company_id) is not null;

  if v_has_target_owner then
    raise exception 'The tenant owner role cannot be changed' using errcode='42501';
  end if;
  if v_has_target_manager and not v_is_super and not v_is_tenant_owner then
    raise exception 'Only the tenant owner can change a manager role' using errcode='42501';
  end if;
  if v_target_company_count>1 then
    raise exception 'Target user has conflicting company role assignments' using errcode='42501';
  end if;
  if v_profile_company is not null and v_target_company_count>0
     and v_target_company is distinct from v_profile_company then
    raise exception 'Target profile and role company assignments do not match' using errcode='42501';
  end if;

  v_target_company := coalesce(v_profile_company,v_target_company);
  if v_target_company is null and v_profile_branch is not null then
    select b.company_id into v_branch_company
    from public.branches b where b.id=v_profile_branch and b.tenant_id=_tenant_id;
    v_target_company := v_branch_company;
  end if;

  if _branch_id is not null then
    select b.company_id into v_branch_company
    from public.branches b
    where b.id=_branch_id and b.tenant_id=_tenant_id and b.is_active=true;
    if not found then
      raise exception 'Branch does not belong to the requested tenant or is inactive' using errcode='23503';
    end if;
    if v_target_company is not null and v_target_company is distinct from v_branch_company then
      raise exception 'Branch belongs to another company' using errcode='42501';
    end if;
    if v_target_company is null and not v_is_super and not v_is_tenant_owner
       and v_profile_hired_by is distinct from _actor_id then
      raise exception 'You cannot assign an unowned user to another company' using errcode='42501';
    end if;
    v_target_company := v_branch_company;
  end if;

  if not v_is_super and not v_is_tenant_owner
     and v_target_company is distinct from v_actor_company then
    raise exception 'You cannot change a role outside your company' using errcode='42501';
  end if;

  delete from public.user_roles
  where user_id=_user_id and tenant_id=_tenant_id;

  insert into public.user_roles(user_id,tenant_id,role,branch_id,company_id,hired_by)
  values(_user_id,_tenant_id,_role,_branch_id,v_target_company,_actor_id);

  update public.profiles
  set branch_id=_branch_id,company_id=coalesce(v_target_company,company_id)
  where id=_user_id and tenant_id=_tenant_id;
end;
$function$;
revoke all on function public.replace_user_role_in_tenant(uuid,uuid,public.app_role,uuid,uuid) from public, anon, authenticated;
grant execute on function public.replace_user_role_in_tenant(uuid,uuid,public.app_role,uuid,uuid) to service_role;

-- A branch transfer cannot silently move an employee into a different company.
create or replace function public.transfer_user_role_branch(
  _user_role_id uuid, _tenant_id uuid, _branch_id uuid
)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public, private, pg_temp
as $function$
declare
  v_target_user uuid;
  v_role_company uuid;
  v_profile_company uuid;
  v_target_company uuid;
  v_branch_company uuid;
  v_updated_profiles integer;
begin
  select ur.user_id,ur.company_id
    into v_target_user,v_role_company
  from public.user_roles ur
  where ur.id=_user_role_id and ur.tenant_id=_tenant_id
  for update;
  if not found then
    raise exception 'Role assignment not found in the requested tenant' using errcode='P0002';
  end if;
  if exists (select 1 from public.super_owners so where so.user_id=v_target_user) then
    raise exception 'The platform Super Owner account is protected' using errcode='42501';
  end if;

  select p.company_id into v_profile_company
  from public.profiles p
  where p.id=v_target_user and p.tenant_id=_tenant_id
  for update;
  if not found then
    raise exception 'Target profile was not found in the requested tenant' using errcode='P0002';
  end if;

  v_target_company := coalesce(v_role_company,v_profile_company);

  if _branch_id is not null then
    select b.company_id into v_branch_company
    from public.branches b
    where b.id=_branch_id and b.tenant_id=_tenant_id and b.is_active=true;
    if not found then
      raise exception 'Branch does not belong to the requested tenant or is inactive' using errcode='23503';
    end if;
    if v_target_company is not null and v_target_company is distinct from v_branch_company then
      raise exception 'Branch transfer cannot cross company boundaries' using errcode='42501';
    end if;
    v_target_company := coalesce(v_target_company,v_branch_company);
  end if;

  update public.user_roles
  set branch_id=_branch_id,company_id=coalesce(v_target_company,company_id)
  where id=_user_role_id and tenant_id=_tenant_id;

  update public.profiles
  set branch_id=_branch_id,company_id=coalesce(v_target_company,company_id)
  where id=v_target_user and tenant_id=_tenant_id;
  get diagnostics v_updated_profiles=row_count;
  if v_updated_profiles=0 then
    raise exception 'Target profile was not found in the requested tenant' using errcode='P0002';
  end if;
end;
$function$;
revoke all on function public.transfer_user_role_branch(uuid,uuid,uuid) from public, anon, authenticated;
grant execute on function public.transfer_user_role_branch(uuid,uuid,uuid) to service_role;

commit;


-- =====================================================================

-- SOURCE MIGRATION: 20261119000008_bind_branch_access_and_helper_actors.sql

-- Bind SECURITY DEFINER authorization helpers to the authenticated actor and
-- ensure tenant owners can access/manage branches across their companies.
begin;

create or replace function private.can_access_branch(_user_id uuid,_tenant_id uuid,_branch_id uuid)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, private, pg_temp
as $function$
  select _user_id=(select auth.uid())
    and (
      exists (
        select 1 from public.super_owners so where so.user_id=_user_id
      )
      or exists (
        select 1 from public.user_roles tenant_owner
        where tenant_owner.user_id=_user_id
          and tenant_owner.tenant_id=_tenant_id
          and tenant_owner.role='owner'
          and tenant_owner.company_id is null
      )
      or exists (
        select 1
        from public.user_roles ur
        join public.branches b on b.id=_branch_id and b.tenant_id=_tenant_id
        where ur.user_id=_user_id and ur.tenant_id=_tenant_id
          and (
            (ur.role in ('owner','manager','accountant')
             and (
               (ur.company_id is not null and b.company_id=ur.company_id)
               or (ur.company_id is null and b.company_id is null)
             ))
            or (ur.branch_id=_branch_id and (ur.company_id is null or b.company_id=ur.company_id))
          )
      )
    );
$function$;
revoke all on function private.can_access_branch(uuid,uuid,uuid) from public, anon;
grant execute on function private.can_access_branch(uuid,uuid,uuid) to authenticated, service_role;

create or replace function private.can_manage_expenses(_user_id uuid,_tenant_id uuid)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, private, pg_temp
as $function$
  select _user_id=(select auth.uid())
    and exists (
      select 1 from public.user_roles
      where user_id=_user_id and tenant_id=_tenant_id
        and role in ('owner','manager','accountant')
    );
$function$;
revoke all on function private.can_manage_expenses(uuid,uuid) from public, anon;
grant execute on function private.can_manage_expenses(uuid,uuid) to authenticated, service_role;

create or replace function private.has_role(_user_id uuid,_tenant_id uuid,_role public.app_role)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, private, pg_temp
as $function$
  select _user_id=(select auth.uid())
    and exists (
      select 1 from public.user_roles
      where user_id=_user_id and tenant_id=_tenant_id and role=_role
    );
$function$;
revoke all on function private.has_role(uuid,uuid,public.app_role) from public, anon;
grant execute on function private.has_role(uuid,uuid,public.app_role) to authenticated, service_role;

create or replace function private.is_tenant_admin(_user_id uuid,_tenant_id uuid)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, private, pg_temp
as $function$
  select _user_id=(select auth.uid())
    and (
      exists (select 1 from public.super_owners so where so.user_id=_user_id)
      or exists (
        select 1 from public.user_roles ur
        where ur.user_id=_user_id and ur.tenant_id=_tenant_id
          and ur.role in ('owner','manager')
      )
    );
$function$;
revoke all on function private.is_tenant_admin(uuid,uuid) from public, anon;
grant execute on function private.is_tenant_admin(uuid,uuid) to authenticated, service_role;

create or replace function private.is_tenant_member(_user_id uuid,_tenant_id uuid)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, private, pg_temp
as $function$
  select _user_id=(select auth.uid())
    and exists (
      select 1 from public.user_roles
      where user_id=_user_id and tenant_id=_tenant_id
    );
$function$;
revoke all on function private.is_tenant_member(uuid,uuid) from public, anon;
grant execute on function private.is_tenant_member(uuid,uuid) to authenticated, service_role;

create or replace function private.user_branch_id(_user_id uuid,_tenant_id uuid)
returns uuid
language sql
stable
security definer
set search_path = pg_catalog, public, private, pg_temp
as $function$
  select case when _user_id=(select auth.uid()) then (
    select branch_id from public.user_roles
    where user_id=_user_id and tenant_id=_tenant_id
    limit 1
  ) else null end;
$function$;
revoke all on function private.user_branch_id(uuid,uuid) from public, anon;
grant execute on function private.user_branch_id(uuid,uuid) to authenticated, service_role;

create or replace function private.user_has_role_in_tenant(_user_id uuid,_tenant_id uuid,_roles text[])
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, private, pg_temp
as $function$
  select _user_id=(select auth.uid())
    and exists (
      select 1 from public.user_roles
      where user_id=_user_id and tenant_id=_tenant_id
        and role::text=any(_roles)
    );
$function$;
revoke all on function private.user_has_role_in_tenant(uuid,uuid,text[]) from public, anon;
grant execute on function private.user_has_role_in_tenant(uuid,uuid,text[]) to authenticated, service_role;

create or replace function private.was_hired_by(_target uuid,_actor uuid,_tenant_id uuid)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, private, pg_temp
as $function$
  select _actor=(select auth.uid())
    and exists (
      select 1 from public.user_roles
      where user_id=_target and tenant_id=_tenant_id and hired_by=_actor
    );
$function$;
revoke all on function private.was_hired_by(uuid,uuid,uuid) from public, anon;
grant execute on function private.was_hired_by(uuid,uuid,uuid) to authenticated, service_role;

-- Tenant owners have tenant-wide branch administration. Company owners/managers
-- remain limited to branches belonging to their assigned company.
drop policy if exists company_scope_branches_insert on public.branches;
create policy company_scope_branches_insert on public.branches
as restrictive for insert to authenticated
with check (
  public.is_super_owner((select auth.uid()))
  or private.is_tenant_owner_user((select auth.uid()),tenant_id)
  or exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid())
      and ur.tenant_id=branches.tenant_id
      and ur.company_id=branches.company_id
      and ur.role in ('owner','manager')
  )
);

drop policy if exists company_scope_branches_update on public.branches;
create policy company_scope_branches_update on public.branches
as restrictive for update to authenticated
using (
  private.can_access_branch((select auth.uid()),tenant_id,id)
)
with check (
  public.is_super_owner((select auth.uid()))
  or private.is_tenant_owner_user((select auth.uid()),tenant_id)
  or exists (
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid())
      and ur.tenant_id=branches.tenant_id
      and ur.company_id=branches.company_id
      and ur.role in ('owner','manager')
  )
);


-- Trigger functions are invoked by PostgreSQL triggers, not by client RPCs.
-- Remove unnecessary direct EXECUTE grants from all API roles.
revoke all on function private.enforce_inventory_reference_tenant() from public, anon, authenticated, service_role;
revoke all on function private.enforce_notification_audience_tenant() from public, anon, authenticated, service_role;
revoke all on function private.enforce_notification_read_tenant() from public, anon, authenticated, service_role;
revoke all on function private.enforce_same_tenant_foreign_key() from public, anon, authenticated, service_role;
revoke all on function private.enforce_tenant_user_membership() from public, anon, authenticated, service_role;
revoke all on function private.prevent_cash_refund_overdraw() from public, anon, authenticated, service_role;

commit;


-- =====================================================================

-- SOURCE MIGRATION: 20261119000009_private_avatar_and_company_asset_scope.sql

-- Separate private user avatars from public catalog/marketing images and
-- scope public asset writes to the owning company.
begin;

create or replace function private.can_manage_company_assets(
  _actor_id uuid,_tenant_id uuid,_company_id uuid,_asset_folder text
)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, private, pg_temp
as $function$
  select _actor_id=(select auth.uid())
    and exists (
      select 1
      from public.user_roles ur
      join public.companies c
        on c.id=_company_id and c.tenant_id=_tenant_id
      where ur.user_id=_actor_id
        and ur.tenant_id=_tenant_id
        and ur.company_id=_company_id
        and ur.role in ('owner','manager')
    )
    and case _asset_folder
      when 'branding' then public.has_permission(_actor_id,_tenant_id,'settings.manage')
      when 'marketing' then public.has_permission(_actor_id,_tenant_id,'settings.manage')
      when 'products' then public.has_permission(_actor_id,_tenant_id,'products.manage')
      when 'branches' then public.has_permission(_actor_id,_tenant_id,'branches.manage')
      when 'categories' then public.has_permission(_actor_id,_tenant_id,'categories.manage')
      when 'avatars' then public.has_permission(_actor_id,_tenant_id,'hr.employees.manage')
      else false
    end;
$function$;
revoke all on function private.can_manage_company_assets(uuid,uuid,uuid,text) from public, anon;
grant execute on function private.can_manage_company_assets(uuid,uuid,uuid,text) to authenticated, service_role;

insert into storage.buckets (id,name,public,file_size_limit,allowed_mime_types)
values (
  'restaurant-private-assets',
  'restaurant-private-assets',
  false,
  5242880,
  array['image/jpeg','image/png','image/webp','image/avif']
)
on conflict (id) do update
set public=false,
    file_size_limit=excluded.file_size_limit,
    allowed_mime_types=excluded.allowed_mime_types;

-- Private avatars: only the owner uploads/changes their own file. Users who can
-- view that employee profile in the tenant/company can receive a signed URL.
drop policy if exists private_profile_avatar_select on storage.objects;
create policy private_profile_avatar_select on storage.objects
for select to authenticated
using (
  bucket_id='restaurant-private-assets'
  and split_part(name,'/',1) ~* '^[0-9a-f-]{36}$'
  and split_part(name,'/',2)='profiles'
  and split_part(name,'/',3) ~* '^[0-9a-f-]{36}$'
  and (
    (
      split_part(name,'/',3)=(select auth.uid())::text
      and (
        public.is_super_owner((select auth.uid()))
        or private.is_tenant_member((select auth.uid()),split_part(name,'/',1)::uuid)
      )
    )
    or private.can_access_creator_company(
      split_part(name,'/',1)::uuid,
      split_part(name,'/',3)::uuid
    )
  )
);

drop policy if exists private_profile_avatar_insert on storage.objects;
create policy private_profile_avatar_insert on storage.objects
for insert to authenticated
with check (
  bucket_id='restaurant-private-assets'
  and split_part(name,'/',1) ~* '^[0-9a-f-]{36}$'
  and split_part(name,'/',2)='profiles'
  and split_part(name,'/',3)=(select auth.uid())::text
  and (
    public.is_super_owner((select auth.uid()))
    or private.is_tenant_member((select auth.uid()),split_part(name,'/',1)::uuid)
  )
);

drop policy if exists private_profile_avatar_update on storage.objects;
create policy private_profile_avatar_update on storage.objects
for update to authenticated
using (
  bucket_id='restaurant-private-assets'
  and split_part(name,'/',1) ~* '^[0-9a-f-]{36}$'
  and split_part(name,'/',2)='profiles'
  and split_part(name,'/',3)=(select auth.uid())::text
  and (
    public.is_super_owner((select auth.uid()))
    or private.is_tenant_member((select auth.uid()),split_part(name,'/',1)::uuid)
  )
)
with check (
  bucket_id='restaurant-private-assets'
  and split_part(name,'/',1) ~* '^[0-9a-f-]{36}$'
  and split_part(name,'/',2)='profiles'
  and split_part(name,'/',3)=(select auth.uid())::text
  and (
    public.is_super_owner((select auth.uid()))
    or private.is_tenant_member((select auth.uid()),split_part(name,'/',1)::uuid)
  )
);

drop policy if exists private_profile_avatar_delete on storage.objects;
create policy private_profile_avatar_delete on storage.objects
for delete to authenticated
using (
  bucket_id='restaurant-private-assets'
  and split_part(name,'/',1) ~* '^[0-9a-f-]{36}$'
  and split_part(name,'/',2)='profiles'
  and split_part(name,'/',3)=(select auth.uid())::text
  and (
    public.is_super_owner((select auth.uid()))
    or private.is_tenant_member((select auth.uid()),split_part(name,'/',1)::uuid)
  )
);

-- The restaurant-assets bucket stays public for public-facing images, but its
-- write paths are limited to tenant-wide assets or the actor's own company.
drop policy if exists restaurant_assets_company_scope_insert on storage.objects;
create policy restaurant_assets_company_scope_insert on storage.objects
as restrictive for insert to authenticated
with check (
  bucket_id <> 'restaurant-assets'
  or (
    split_part(name,'/',1) ~* '^[0-9a-f-]{36}$'
    and (
      (
        split_part(name,'/',2) in ('branding','marketing','products','branches','categories','avatars')
        and (
          public.is_super_owner((select auth.uid()))
          or private.is_tenant_owner_user((select auth.uid()),split_part(name,'/',1)::uuid)
        )
      )
      or (
        split_part(name,'/',2)='companies'
        and split_part(name,'/',3) ~* '^[0-9a-f-]{36}$'
        and split_part(name,'/',4) in ('branding','marketing','products','branches','categories','avatars')
        and (
          public.is_super_owner((select auth.uid()))
          or private.is_tenant_owner_user((select auth.uid()),split_part(name,'/',1)::uuid)
          or private.can_manage_company_assets(
            (select auth.uid()),
            split_part(name,'/',1)::uuid,
            split_part(name,'/',3)::uuid,
            split_part(name,'/',4)
          )
        )
      )
    )
  )
);

drop policy if exists restaurant_assets_company_scope_update on storage.objects;
create policy restaurant_assets_company_scope_update on storage.objects
as restrictive for update to authenticated
using (
  bucket_id <> 'restaurant-assets'
  or (
    split_part(name,'/',1) ~* '^[0-9a-f-]{36}$'
    and (
      (
        split_part(name,'/',2) in ('branding','marketing','products','branches','categories','avatars')
        and (
          public.is_super_owner((select auth.uid()))
          or private.is_tenant_owner_user((select auth.uid()),split_part(name,'/',1)::uuid)
        )
      )
      or (
        split_part(name,'/',2)='companies'
        and split_part(name,'/',3) ~* '^[0-9a-f-]{36}$'
        and split_part(name,'/',4) in ('branding','marketing','products','branches','categories','avatars')
        and (
          public.is_super_owner((select auth.uid()))
          or private.is_tenant_owner_user((select auth.uid()),split_part(name,'/',1)::uuid)
          or private.can_manage_company_assets(
            (select auth.uid()),
            split_part(name,'/',1)::uuid,
            split_part(name,'/',3)::uuid,
            split_part(name,'/',4)
          )
        )
      )
    )
  )
)
with check (
  bucket_id <> 'restaurant-assets'
  or (
    split_part(name,'/',1) ~* '^[0-9a-f-]{36}$'
    and (
      (
        split_part(name,'/',2) in ('branding','marketing','products','branches','categories','avatars')
        and (
          public.is_super_owner((select auth.uid()))
          or private.is_tenant_owner_user((select auth.uid()),split_part(name,'/',1)::uuid)
        )
      )
      or (
        split_part(name,'/',2)='companies'
        and split_part(name,'/',3) ~* '^[0-9a-f-]{36}$'
        and split_part(name,'/',4) in ('branding','marketing','products','branches','categories','avatars')
        and (
          public.is_super_owner((select auth.uid()))
          or private.is_tenant_owner_user((select auth.uid()),split_part(name,'/',1)::uuid)
          or private.can_manage_company_assets(
            (select auth.uid()),
            split_part(name,'/',1)::uuid,
            split_part(name,'/',3)::uuid,
            split_part(name,'/',4)
          )
        )
      )
    )
  )
);

drop policy if exists restaurant_assets_company_scope_delete on storage.objects;
create policy restaurant_assets_company_scope_delete on storage.objects
as restrictive for delete to authenticated
using (
  bucket_id <> 'restaurant-assets'
  or (
    split_part(name,'/',1) ~* '^[0-9a-f-]{36}$'
    and (
      (
        split_part(name,'/',2) in ('branding','marketing','products','branches','categories','avatars')
        and (
          public.is_super_owner((select auth.uid()))
          or private.is_tenant_owner_user((select auth.uid()),split_part(name,'/',1)::uuid)
        )
      )
      or (
        split_part(name,'/',2)='companies'
        and split_part(name,'/',3) ~* '^[0-9a-f-]{36}$'
        and split_part(name,'/',4) in ('branding','marketing','products','branches','categories','avatars')
        and (
          public.is_super_owner((select auth.uid()))
          or private.is_tenant_owner_user((select auth.uid()),split_part(name,'/',1)::uuid)
          or private.can_manage_company_assets(
            (select auth.uid()),
            split_part(name,'/',1)::uuid,
            split_part(name,'/',3)::uuid,
            split_part(name,'/',4)
          )
        )
      )
    )
  )
);

commit;

-- SOURCE MIGRATION: 20261119010000_pre_sale_security_performance_hardening.sql
-- BEGIN MIGRATION: 20261119010000_pre_sale_security_performance_hardening.sql
-- Reject NULL, non-array, and empty customer-credit POS item payloads.
-- Remove only legacy permissive policies whose expressions were verified to be
-- byte-for-byte equivalent to the newer permission_scope SELECT policies.
begin;

create or replace function public.create_sale_with_customer(
  _tenant_id uuid,
  _branch_id uuid,
  _cashier_id uuid,
  _session_id uuid,
  _discount numeric,
  _customer_id uuid,
  _paid_amount numeric,
  _paid_method public.payment_method,
  _items jsonb
) returns public.sales
language plpgsql
security definer
set search_path = pg_catalog, public, private, pg_temp
as $function$
declare
  v_tax_rate numeric(5,2);
  v_subtotal numeric(12,2) := 0;
  v_discount numeric(12,2);
  v_taxable numeric(12,2);
  v_tax_amount numeric(12,2);
  v_total numeric(12,2);
  v_paid numeric(12,2);
  v_new_debt numeric(12,2);
  v_existing_debt numeric(14,2);
  v_customer public.customers%rowtype;
  v_item jsonb;
  v_product public.products%rowtype;
  v_product_id uuid;
  v_quantity numeric(12,3);
  v_sale public.sales%rowtype;
begin
  if auth.uid() is null or auth.uid() <> _cashier_id then
    raise exception 'Authenticated cashier identity mismatch' using errcode='42501';
  end if;
  if not public.has_permission(auth.uid(),_tenant_id,'pos.create_sale') then
    raise exception 'Permission denied: pos.create_sale' using errcode='42501';
  end if;
  if not private.can_access_branch(auth.uid(),_tenant_id,_branch_id) then
    raise exception 'You cannot create sales in this branch' using errcode='42501';
  end if;
  if not exists (
    select 1 from public.cash_sessions cs
     where cs.id=_session_id and cs.tenant_id=_tenant_id
       and cs.branch_id=_branch_id and cs.cashier_id=_cashier_id and cs.status='open'
     for update
  ) then
    raise exception 'An open cashier session for this branch is required' using errcode='55000';
  end if;
  -- Validate the JSON type before calling jsonb_array_length. A NULL input
  -- makes the old IF condition evaluate to NULL and could bypass this guard.
  if _items is null or jsonb_typeof(_items) is distinct from 'array' then
    raise exception 'Sale must contain between 1 and 300 items' using errcode='22023';
  end if;
  if jsonb_array_length(_items)=0 or jsonb_array_length(_items)>300 then
    raise exception 'Sale must contain between 1 and 300 items' using errcode='22023';
  end if;
  if _paid_amount is null or _paid_amount<0 or _paid_amount='NaN'::numeric
     or _paid_method not in ('cash','card','transfer') then
    raise exception 'Invalid initial payment' using errcode='22023';
  end if;

  if _customer_id is not null then
    select * into v_customer from public.customers
     where id=_customer_id and tenant_id=_tenant_id and is_active=true
     for update;
    if not found then raise exception 'Customer is unavailable or belongs to another tenant' using errcode='23503'; end if;
  end if;

  select tax_rate into v_tax_rate from public.tenants where id=_tenant_id;
  if not found then raise exception 'Tenant not found' using errcode='P0002'; end if;

  for v_item in
    select value from jsonb_array_elements(_items) order by (value->>'product_id')::uuid
  loop
    v_product_id := (v_item->>'product_id')::uuid;
    v_quantity := (v_item->>'quantity')::numeric;
    if v_quantity is null or v_quantity<=0 or v_quantity>999999.999 then
      raise exception 'Invalid item quantity' using errcode='22023';
    end if;
    select * into v_product from public.products
     where id=v_product_id and tenant_id=_tenant_id and is_active=true for update;
    if not found then raise exception 'Product is unavailable or belongs to another tenant' using errcode='23503'; end if;
    v_subtotal := v_subtotal + round(v_product.sale_price*v_quantity,2);
  end loop;

  v_discount := coalesce(_discount,0);
  if v_discount<0 or v_discount>v_subtotal then raise exception 'Discount must be between zero and subtotal' using errcode='22023'; end if;
  v_taxable := greatest(v_subtotal-v_discount,0);
  v_tax_amount := round(v_taxable*(v_tax_rate/100),2);
  v_total := round(v_taxable+v_tax_amount,2);
  if _paid_amount>v_total then raise exception 'Initial payment exceeds invoice total' using errcode='22023'; end if;
  if _customer_id is null and _paid_amount<>v_total then
    raise exception 'Select a customer for credit or partial payment' using errcode='22023';
  end if;

  v_paid := round(_paid_amount,2);
  v_new_debt := greatest(v_total-v_paid,0);
  if _customer_id is not null and v_new_debt>0 then
    select coalesce(sum(
      greatest(s.total
        - coalesce((select sum(p.amount) from public.payments p where p.sale_id=s.id and p.tenant_id=s.tenant_id),0)
        - coalesce((select sum(cp.amount) from public.customer_payments cp where cp.sale_id=s.id and cp.tenant_id=s.tenant_id),0)
        - coalesce((select sum(r.total) from public.sale_refunds r where r.sale_id=s.id and r.tenant_id=s.tenant_id),0),0)
    ),0)
    into v_existing_debt
    from public.sales s
    where s.tenant_id=_tenant_id and s.customer_id=_customer_id and s.status='completed';

    if v_existing_debt+v_new_debt>v_customer.credit_limit then
      raise exception 'Customer credit limit exceeded. Available credit: %',
        greatest(v_customer.credit_limit-v_existing_debt,0) using errcode='22023';
    end if;
  end if;

  insert into public.sales(
    tenant_id,branch_id,cashier_id,session_id,invoice_no,
    subtotal,discount,tax_amount,total,payment_method,customer_id
  ) values (
    _tenant_id,_branch_id,_cashier_id,_session_id,0,
    v_subtotal,v_discount,v_tax_amount,v_total,
    case when v_paid=v_total then _paid_method when v_paid=0 then 'credit'::public.payment_method else 'mixed'::public.payment_method end,
    _customer_id
  ) returning * into v_sale;

  for v_item in
    select value from jsonb_array_elements(_items) order by (value->>'product_id')::uuid
  loop
    v_product_id := (v_item->>'product_id')::uuid;
    v_quantity := (v_item->>'quantity')::numeric;
    select * into v_product from public.products
     where id=v_product_id and tenant_id=_tenant_id and is_active=true for update;
    if not found then raise exception 'Product became unavailable during checkout' using errcode='23503'; end if;
    insert into public.sale_items(
      tenant_id,sale_id,product_id,product_name,quantity,unit_price,tax_rate,line_total,cost_price_snapshot
    )
    values(
      _tenant_id,v_sale.id,v_product.id,v_product.name,v_quantity,v_product.sale_price,v_tax_rate,
      round(v_product.sale_price*v_quantity,2),v_product.cost_price
    );
  end loop;

  if v_paid>0 then
    insert into public.payments(tenant_id,sale_id,method,amount)
    values(_tenant_id,v_sale.id,_paid_method,v_paid);
  end if;
  return v_sale;
end;
$function$;

drop policy if exists "Tenant members view branches" on public.branches;
drop policy if exists "Tenant members view categories" on public.categories;
drop policy if exists "Tenant members view customers" on public.customers;
drop policy if exists "Members view inventory in accessible branches" on public.inventory;
drop policy if exists "Members view txns in accessible branches" on public.inventory_transactions;
drop policy if exists "Tenant members view products" on public.products;
drop policy if exists "Members view purchases in accessible branches" on public.purchases;
drop policy if exists "Members view sales in accessible branches" on public.sales;
drop policy if exists "Members view suppliers" on public.suppliers;

commit;

-- END MIGRATION: 20261119010000_pre_sale_security_performance_hardening.sql

-- SOURCE MIGRATION: 20261120000000_move_authenticated_definers_to_private_wrappers.sql
-- Keep existing RPC names stable while moving privileged implementations out of
-- the exposed public API schema. Public wrappers run as SECURITY INVOKER and
-- delegate to private SECURITY DEFINER implementations with a fixed search_path.
BEGIN;

CREATE SCHEMA IF NOT EXISTS private;
GRANT USAGE ON SCHEMA private TO authenticated, service_role;

DO $migration$
DECLARE
  r record;
  v_call_args text;
  v_wrapper_args text;
  v_return_type text;
  v_identity_args text;
  v_body text;
BEGIN
  FOR r IN
    SELECT p.oid,
           p.proname,
           pg_get_function_identity_arguments(p.oid) AS identity_args,
           pg_get_function_arguments(p.oid) AS wrapper_args,
           pg_get_function_result(p.oid) AS return_type,
           p.pronargs
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.prosecdef
      AND has_function_privilege('authenticated', p.oid, 'EXECUTE')
    ORDER BY p.proname, p.oid
  LOOP
    v_identity_args := r.identity_args;
    v_wrapper_args := r.wrapper_args;
    v_return_type := r.return_type;

    SELECT string_agg('$' || g.i::text, ', ' ORDER BY g.i)
      INTO v_call_args
    FROM generate_series(1, r.pronargs) AS g(i);

    v_body := format(
      'SELECT private.%I(%s);',
      r.proname,
      coalesce(v_call_args, '')
    );

    EXECUTE format(
      'ALTER FUNCTION public.%I(%s) SET SCHEMA private',
      r.proname,
      v_identity_args
    );

    EXECUTE format(
      'REVOKE ALL ON FUNCTION private.%I(%s) FROM PUBLIC, anon',
      r.proname,
      v_identity_args
    );
    EXECUTE format(
      'GRANT EXECUTE ON FUNCTION private.%I(%s) TO authenticated, service_role',
      r.proname,
      v_identity_args
    );

    EXECUTE format(
      'CREATE FUNCTION public.%I(%s) RETURNS %s LANGUAGE sql SECURITY INVOKER SET search_path TO pg_catalog, public, private AS %L',
      r.proname,
      v_wrapper_args,
      v_return_type,
      v_body
    );

    EXECUTE format(
      'REVOKE ALL ON FUNCTION public.%I(%s) FROM PUBLIC, anon',
      r.proname,
      v_identity_args
    );
    EXECUTE format(
      'GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated, service_role',
      r.proname,
      v_identity_args
    );
  END LOOP;
END;
$migration$;

COMMIT;

-- END MIGRATION: 20261120000000_move_authenticated_definers_to_private_wrappers.sql


-- =====================================================================

-- SOURCE MIGRATION: 20261120010000_secure_leave_decisions_and_deletion.sql
-- =====================================================================

-- Harden leave request decisions, date validation, and deletion.
-- Existing leave records are retained; new decisions get separate approval/rejection metadata.
begin;

alter table public.leave_requests
  add column if not exists rejected_by uuid,
  add column if not exists rejected_at timestamptz;

alter table public.leave_requests
  add constraint leave_requests_valid_date_range
  check (start_date <= end_date) not valid;

alter table public.leave_requests
  add constraint leave_requests_positive_days
  check (days_count > 0) not valid;

create or replace function public.validate_leave_request_transition()
returns trigger
language plpgsql
security invoker
set search_path = pg_catalog, public, pg_temp
as $$
begin
  if new.start_date > new.end_date then
    raise exception 'تاريخ نهاية الإجازة يجب ألا يسبق تاريخ بدايتها' using errcode = '22007';
  end if;
  if new.days_count <= 0 then
    raise exception 'عدد أيام الإجازة يجب أن يكون أكبر من صفر' using errcode = '22023';
  end if;

  if tg_op = 'UPDATE' and new.status is distinct from old.status then
    if old.status <> 'pending' then
      raise exception 'لا يمكن تغيير قرار طلب إجازة تمت معالجته' using errcode = '55000';
    end if;

    if new.status = 'approved' then
      if new.approved_by is null or new.approved_at is null then
        raise exception 'بيانات اعتماد الإجازة غير مكتملة' using errcode = '23514';
      end if;
      new.rejected_by := null;
      new.rejected_at := null;
      new.rejection_reason := null;
    elsif new.status = 'rejected' then
      if new.rejected_by is null or new.rejected_at is null
         or nullif(btrim(new.rejection_reason), '') is null then
        raise exception 'يجب تسجيل سبب الرفض وهوية الرافض ووقت الرفض' using errcode = '23514';
      end if;
      new.approved_by := null;
      new.approved_at := null;
    elsif new.status not in ('cancelled') then
      raise exception 'حالة الإجازة المطلوبة غير مسموح بها' using errcode = '23514';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_validate_leave_request_transition on public.leave_requests;
create trigger trg_validate_leave_request_transition
before insert or update on public.leave_requests
for each row execute function public.validate_leave_request_transition();

create or replace function public.prevent_deleting_payroll_linked_leave()
returns trigger
language plpgsql
security invoker
set search_path = pg_catalog, public, pg_temp
as $$
begin
  if exists (
    select 1
    from public.payroll_items pi
    join public.payroll_runs pr
      on pr.id = pi.payroll_run_id
     and pr.tenant_id = pi.tenant_id
    where pi.tenant_id = old.tenant_id
      and pi.employee_id = old.employee_id
      and pi.leave_days > 0
      and pr.status in ('approved', 'paid')
      and make_date(pr.period_year, pr.period_month, 1)
          <= date_trunc('month', old.end_date)::date
      and (make_date(pr.period_year, pr.period_month, 1) + interval '1 month - 1 day')::date
          >= date_trunc('month', old.start_date)::date
  ) then
    raise exception 'لا يمكن حذف إجازة احتسبت ضمن مسير رواتب معتمد أو مدفوع' using errcode = '55000';
  end if;
  return old;
end;
$$;

drop trigger if exists trg_prevent_deleting_payroll_linked_leave on public.leave_requests;
create trigger trg_prevent_deleting_payroll_linked_leave
before delete on public.leave_requests
for each row execute function public.prevent_deleting_payroll_linked_leave();

-- A delete requires a tenant owner/manager or the platform Super Owner.
-- The existing restrictive company boundary policy remains in force as an additional guard.
drop policy if exists permission_gate_leave_requests_delete on public.leave_requests;
create policy permission_gate_leave_requests_delete
on public.leave_requests as restrictive
for delete to authenticated
using (
  public.is_super_owner((select auth.uid()))
  or private.user_has_role_in_tenant((select auth.uid()), tenant_id, array['owner','manager']::text[])
);

-- Keep decision writes limited to an unprocessed request and a matching explicit permission.
drop policy if exists permission_gate_leave_requests_update_decision on public.leave_requests;
create policy permission_gate_leave_requests_update_decision
on public.leave_requests as restrictive
for update to authenticated
using (
  status = 'pending'
  and (
    public.is_super_owner((select auth.uid()))
    or private.has_permission((select auth.uid()), tenant_id, 'hr.leaves.approve')
    or private.has_permission((select auth.uid()), tenant_id, 'hr.leaves.reject')
    or (
      exists (
        select 1 from public.employees e
        where e.id = leave_requests.employee_id
          and e.tenant_id = leave_requests.tenant_id
          and e.user_id = (select auth.uid())
      )
    )
  )
)
with check (
  public.is_super_owner((select auth.uid()))
  or (
    status = 'approved'
    and private.has_permission((select auth.uid()), tenant_id, 'hr.leaves.approve')
  )
  or (
    status = 'rejected'
    and private.has_permission((select auth.uid()), tenant_id, 'hr.leaves.reject')
  )
  or (
    status = 'pending'
    and exists (
      select 1 from public.employees e
      where e.id = leave_requests.employee_id
        and e.tenant_id = leave_requests.tenant_id
        and e.user_id = (select auth.uid())
    )
  )
);

commit;

-- END MIGRATION: 20261120010000_secure_leave_decisions_and_deletion.sql


-- =====================================================================

-- SOURCE MIGRATION: 20261120020000_leave_rejection_actor_integrity.sql
-- =====================================================================
-- Preserve tenant-bound identity for the user rejecting a leave request.
-- The main leave workflow migration adds the rejection columns; this migration
-- adds the same tenant-membership and self-approval protections used for approval.
begin;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conrelid='public.leave_requests'::regclass
      and conname='leave_requests_rejected_by_fkey'
  ) then
    alter table public.leave_requests
      add constraint leave_requests_rejected_by_fkey
      foreign key (rejected_by) references auth.users(id) on delete set null not valid;
  end if;
end $$;

do $$
begin
  if not exists (
    select 1 from pg_trigger
    where tgrelid='public.leave_requests'::regclass
      and tgname='trg_tenant_user_leave_requests_rejected_by'
      and not tgisinternal
  ) then
    create trigger trg_tenant_user_leave_requests_rejected_by
    before insert or update of rejected_by, tenant_id on public.leave_requests
    for each row execute function private.enforce_tenant_user_membership('rejected_by');
  end if;
end $$;

create or replace function public.prevent_leave_self_approval()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  if auth.uid() is not null
     and (
       old.created_by = auth.uid()
       or exists (
         select 1 from public.employees e
         where e.id = old.employee_id and e.user_id = auth.uid()
       )
     )
     and (
       new.status is distinct from old.status
       or new.created_by is distinct from old.created_by
       or new.employee_id is distinct from old.employee_id
       or new.tenant_id is distinct from old.tenant_id
       or new.approved_by is distinct from old.approved_by
       or new.approved_at is distinct from old.approved_at
       or new.rejected_by is distinct from old.rejected_by
       or new.rejected_at is distinct from old.rejected_at
       or new.rejection_reason is distinct from old.rejection_reason
     )
  then
    raise exception 'لا يمكنك اعتماد أو تغيير حالة طلب الإجازة الخاص بك'
      using errcode = '42501';
  end if;
  return new;
end;
$$;

commit;

-- END MIGRATION: 20261120020000_leave_rejection_actor_integrity.sql

-- SOURCE MIGRATION: 20261120030000_enforce_company_scope_marketing_reads.sql
-- Remove the legacy tenant-wide SELECT policy. It was permissive and therefore
-- OR-combined with company_scope_marketing_campaigns_select, exposing every
-- company's campaign metadata to any tenant member.
BEGIN;

DROP POLICY IF EXISTS "Tenant members read marketing campaigns"
  ON public.marketing_campaigns;

-- Keep a permissive tenant-membership gate so RLS can evaluate SELECT;
-- the existing restrictive company-scope policy is then AND-applied and is
-- the actual row boundary.
CREATE POLICY "Tenant members read scoped marketing campaigns"
  ON public.marketing_campaigns
  AS PERMISSIVE
  FOR SELECT TO authenticated
  USING (
    private.is_tenant_member((select auth.uid()), tenant_id)
    OR private.is_super_owner((select auth.uid()))
  );

COMMIT;

-- END MIGRATION: 20261120030000_enforce_company_scope_marketing_reads.sql

-- SOURCE MIGRATION: 20261120040000_kitchen_order_workflow.sql
-- Kitchen display foundation: immutable sales remain the financial source of truth;
-- kitchen progress is tracked in a separate branch-scoped operational ledger.
BEGIN;

CREATE TABLE IF NOT EXISTS public.kitchen_orders (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id uuid NOT NULL REFERENCES public.tenants(id) ON DELETE RESTRICT,
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  sale_id uuid NOT NULL UNIQUE REFERENCES public.sales(id) ON DELETE RESTRICT,
  status text NOT NULL DEFAULT 'new'
    CHECK (status IN ('new','preparing','ready','delivered','cancelled')),
  notes text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  ready_at timestamptz,
  delivered_at timestamptz
);

CREATE TABLE IF NOT EXISTS public.kitchen_order_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id uuid NOT NULL REFERENCES public.tenants(id) ON DELETE RESTRICT,
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  kitchen_order_id uuid NOT NULL REFERENCES public.kitchen_orders(id) ON DELETE RESTRICT,
  actor_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  old_status text,
  new_status text NOT NULL,
  notes text,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS kitchen_orders_branch_status_created_idx
  ON public.kitchen_orders (tenant_id, branch_id, status, created_at);
CREATE INDEX IF NOT EXISTS kitchen_order_events_order_created_idx
  ON public.kitchen_order_events (kitchen_order_id, created_at DESC);

ALTER TABLE public.kitchen_orders ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.kitchen_order_events ENABLE ROW LEVEL SECURITY;

INSERT INTO public.permissions (key,label_ar,label_en,category,description)
VALUES
  ('kitchen.view','عرض شاشة المطبخ','View kitchen display','operations','View kitchen orders in assigned branches'),
  ('kitchen.manage','تحديث حالة طلبات المطبخ','Manage kitchen orders','operations','Advance kitchen order workflow'),
  ('tables.view','عرض الطاولات','View restaurant tables','operations','View restaurant table availability'),
  ('tables.manage','إدارة الطاولات','Manage restaurant tables','operations','Create and update restaurant tables')
ON CONFLICT (key) DO NOTHING;

INSERT INTO public.role_permissions (tenant_id,role_kind,builtin_role,custom_role_id,permission_key)
VALUES
  (NULL,'builtin','kitchen',NULL,'kitchen.view'),
  (NULL,'builtin','kitchen',NULL,'kitchen.manage'),
  (NULL,'builtin','waiter',NULL,'kitchen.view'),
  (NULL,'builtin','cashier',NULL,'kitchen.view'),
  (NULL,'builtin','owner',NULL,'kitchen.view'),
  (NULL,'builtin','owner',NULL,'kitchen.manage'),
  (NULL,'builtin','manager',NULL,'kitchen.view'),
  (NULL,'builtin','manager',NULL,'kitchen.manage'),
  (NULL,'builtin','owner',NULL,'tables.view'),
  (NULL,'builtin','owner',NULL,'tables.manage'),
  (NULL,'builtin','manager',NULL,'tables.view'),
  (NULL,'builtin','manager',NULL,'tables.manage'),
  (NULL,'builtin','cashier',NULL,'tables.view'),
  (NULL,'builtin','waiter',NULL,'tables.view')
ON CONFLICT DO NOTHING;

DROP POLICY IF EXISTS kitchen_orders_branch_select ON public.kitchen_orders;
CREATE POLICY kitchen_orders_branch_select ON public.kitchen_orders
FOR SELECT TO authenticated
USING (
  private.has_permission((select auth.uid()),tenant_id,'kitchen.view')
  AND private.can_access_branch((select auth.uid()),tenant_id,branch_id)
);

DROP POLICY IF EXISTS kitchen_events_branch_select ON public.kitchen_order_events;
CREATE POLICY kitchen_events_branch_select ON public.kitchen_order_events
FOR SELECT TO authenticated
USING (
  private.has_permission((select auth.uid()),tenant_id,'kitchen.view')
  AND private.can_access_branch((select auth.uid()),tenant_id,branch_id)
);

REVOKE INSERT, UPDATE, DELETE ON public.kitchen_orders FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE ON public.kitchen_order_events FROM anon, authenticated;
GRANT SELECT ON public.kitchen_orders, public.kitchen_order_events TO authenticated;

-- The kitchen sees only sales explicitly surfaced through its own branch-scoped
-- queue permission; this does not grant general sales access.
DROP POLICY IF EXISTS kitchen_view_sales_select ON public.sales;
CREATE POLICY kitchen_view_sales_select ON public.sales
AS PERMISSIVE FOR SELECT TO authenticated
USING (
  private.has_permission((select auth.uid()),tenant_id,'kitchen.view')
  AND private.can_access_branch((select auth.uid()),tenant_id,branch_id)
);

-- Existing restrictive sales permission gates must explicitly allow kitchen
-- staff to read only the sale/item snapshots needed for their own queue.
DROP POLICY IF EXISTS permission_gate_sales_select ON public.sales;
CREATE POLICY permission_gate_sales_select ON public.sales
AS RESTRICTIVE FOR SELECT TO authenticated
USING (
  private.has_permission((select auth.uid()),tenant_id,'sales.view')
  OR private.has_permission((select auth.uid()),tenant_id,'kitchen.view')
);

DROP POLICY IF EXISTS permission_gate_sale_items_select ON public.sale_items;
CREATE POLICY permission_gate_sale_items_select ON public.sale_items
AS RESTRICTIVE FOR SELECT TO authenticated
USING (
  private.has_permission((select auth.uid()),tenant_id,'sales.view')
  OR private.has_permission((select auth.uid()),tenant_id,'kitchen.view')
);

DROP POLICY IF EXISTS kitchen_view_sale_items_select ON public.sale_items;
CREATE POLICY kitchen_view_sale_items_select ON public.sale_items
AS PERMISSIVE FOR SELECT TO authenticated
USING (
  EXISTS (
    SELECT 1 FROM public.sales s
    WHERE s.id=sale_items.sale_id
      AND s.tenant_id=sale_items.tenant_id
      AND private.has_permission((select auth.uid()),s.tenant_id,'kitchen.view')
      AND private.can_access_branch((select auth.uid()),s.tenant_id,s.branch_id)
  )
);

CREATE OR REPLACE FUNCTION private.create_kitchen_order_for_sale()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $$
DECLARE
  v_order_id uuid;
BEGIN
  IF NEW.status::text <> 'completed' THEN
    RETURN NEW;
  END IF;

  INSERT INTO public.kitchen_orders (tenant_id,branch_id,sale_id,status)
  VALUES (NEW.tenant_id,NEW.branch_id,NEW.id,'new')
  ON CONFLICT (sale_id) DO NOTHING
  RETURNING id INTO v_order_id;

  IF v_order_id IS NOT NULL THEN
    INSERT INTO public.kitchen_order_events
      (tenant_id,branch_id,kitchen_order_id,actor_id,old_status,new_status,notes)
    VALUES
      (NEW.tenant_id,NEW.branch_id,v_order_id,auth.uid(),NULL,'new','تم إرسال الطلب إلى المطبخ');
  END IF;
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.create_kitchen_order_for_sale() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_create_kitchen_order_for_sale ON public.sales;
CREATE TRIGGER trg_create_kitchen_order_for_sale
AFTER INSERT ON public.sales
FOR EACH ROW EXECUTE FUNCTION private.create_kitchen_order_for_sale();

CREATE OR REPLACE FUNCTION private.set_kitchen_order_status(
  _order_id uuid,
  _new_status text,
  _notes text DEFAULT NULL
)
RETURNS public.kitchen_orders
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $$
DECLARE
  v_actor uuid := auth.uid();
  v_order public.kitchen_orders%ROWTYPE;
  v_updated public.kitchen_orders%ROWTYPE;
  v_valid_transition boolean := false;
BEGIN
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501';
  END IF;

  SELECT * INTO v_order
  FROM public.kitchen_orders
  WHERE id=_order_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Kitchen order not found' USING ERRCODE='P0002';
  END IF;

  IF NOT private.has_permission(v_actor,v_order.tenant_id,'kitchen.manage')
     OR NOT private.can_access_branch(v_actor,v_order.tenant_id,v_order.branch_id) THEN
    RAISE EXCEPTION 'Permission denied for this kitchen order' USING ERRCODE='42501';
  END IF;

  v_valid_transition :=
    (v_order.status='new' AND _new_status IN ('preparing','cancelled'))
    OR (v_order.status='preparing' AND _new_status IN ('ready','cancelled'))
    OR (v_order.status='ready' AND _new_status='delivered');

  IF NOT v_valid_transition THEN
    RAISE EXCEPTION 'Invalid kitchen order status transition: % -> %',v_order.status,_new_status
      USING ERRCODE='22023';
  END IF;

  UPDATE public.kitchen_orders
  SET status=_new_status,
      notes=CASE WHEN _notes IS NULL THEN notes ELSE left(_notes,1000) END,
      ready_at=CASE WHEN _new_status='ready' THEN now() ELSE ready_at END,
      delivered_at=CASE WHEN _new_status='delivered' THEN now() ELSE delivered_at END,
      updated_at=now()
  WHERE id=_order_id
  RETURNING * INTO v_updated;

  INSERT INTO public.kitchen_order_events
    (tenant_id,branch_id,kitchen_order_id,actor_id,old_status,new_status,notes)
  VALUES
    (v_order.tenant_id,v_order.branch_id,v_order.id,v_actor,v_order.status,_new_status,_notes);

  RETURN v_updated;
END;
$$;

REVOKE ALL ON FUNCTION private.set_kitchen_order_status(uuid,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.set_kitchen_order_status(uuid,text,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.set_kitchen_order_status(
  _order_id uuid,
  _new_status text,
  _notes text DEFAULT NULL
)
RETURNS public.kitchen_orders
LANGUAGE sql
SECURITY INVOKER
SET search_path = pg_catalog, public, private
AS $$
  SELECT private.set_kitchen_order_status(_order_id,_new_status,_notes);
$$;

REVOKE ALL ON FUNCTION public.set_kitchen_order_status(uuid,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_kitchen_order_status(uuid,text,text) TO authenticated;

-- Supabase Realtime drives the display without polling the whole sales ledger.
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname='supabase_realtime') THEN
    IF NOT EXISTS (
      SELECT 1 FROM pg_publication_tables
      WHERE pubname='supabase_realtime' AND schemaname='public' AND tablename='kitchen_orders'
    ) THEN
      ALTER PUBLICATION supabase_realtime ADD TABLE public.kitchen_orders;
    END IF;
  END IF;
END $$;

COMMIT;

-- END MIGRATION: 20261120040000_kitchen_order_workflow.sql

-- SOURCE MIGRATION: 20261120050000_restaurant_tables_pos_order_types.sql
-- Restaurant table management and POS order-type foundation.
-- Additive only: preserves all existing sales, payments, inventory and tenant data.
BEGIN;

CREATE TABLE IF NOT EXISTS public.restaurant_tables (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id uuid NOT NULL REFERENCES public.tenants(id) ON DELETE RESTRICT,
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  name text NOT NULL CHECK (char_length(btrim(name)) BETWEEN 1 AND 80),
  capacity integer NOT NULL DEFAULT 2 CHECK (capacity BETWEEN 1 AND 100),
  section_name text,
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active','reserved','disabled')),
  current_sale_id uuid REFERENCES public.sales(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT restaurant_tables_branch_name_unique UNIQUE (tenant_id,branch_id,name)
);

CREATE INDEX IF NOT EXISTS restaurant_tables_branch_status_idx
  ON public.restaurant_tables (tenant_id,branch_id,status,name);
CREATE INDEX IF NOT EXISTS restaurant_tables_current_sale_idx
  ON public.restaurant_tables (current_sale_id) WHERE current_sale_id IS NOT NULL;

ALTER TABLE public.sales
  ADD COLUMN IF NOT EXISTS order_type text NOT NULL DEFAULT 'takeaway'
    CHECK (order_type IN ('dine_in','takeaway','delivery')),
  ADD COLUMN IF NOT EXISTS table_id uuid REFERENCES public.restaurant_tables(id) ON DELETE RESTRICT,
  ADD COLUMN IF NOT EXISTS delivery_customer_name text,
  ADD COLUMN IF NOT EXISTS delivery_customer_phone text,
  ADD COLUMN IF NOT EXISTS delivery_address text,
  ADD COLUMN IF NOT EXISTS delivery_fee numeric(12,2) NOT NULL DEFAULT 0
    CHECK (delivery_fee >= 0);

CREATE INDEX IF NOT EXISTS sales_table_active_idx
  ON public.sales (tenant_id,branch_id,table_id,created_at DESC)
  WHERE table_id IS NOT NULL AND status='completed';

ALTER TABLE public.restaurant_tables ENABLE ROW LEVEL SECURITY;

-- Prevent browser clients from forging or clearing current_sale_id. Only the
-- SECURITY DEFINER checkout/release routines may change occupancy.
REVOKE INSERT, UPDATE, DELETE ON public.restaurant_tables FROM anon, authenticated;
GRANT SELECT ON public.restaurant_tables TO authenticated;
GRANT INSERT (tenant_id,branch_id,name,capacity,section_name,status)
  ON public.restaurant_tables TO authenticated;
GRANT UPDATE (name,capacity,section_name,status)
  ON public.restaurant_tables TO authenticated;
GRANT DELETE ON public.restaurant_tables TO authenticated;

INSERT INTO public.permissions (key,label_ar,label_en,category,description)
VALUES
 ('tables.view','عرض الطاولات','View restaurant tables','operations','View tables in assigned branches'),
 ('tables.manage','إدارة الطاولات','Manage restaurant tables','operations','Create, update and release tables')
ON CONFLICT (key) DO NOTHING;

INSERT INTO public.role_permissions (tenant_id,role_kind,builtin_role,custom_role_id,permission_key)
SELECT NULL,'builtin',role_name::public.app_role,NULL,permission_key
FROM (VALUES
 ('owner','tables.view'),('owner','tables.manage'),
 ('manager','tables.view'),('manager','tables.manage'),
 ('cashier','tables.view'),('waiter','tables.view'),('kitchen','tables.view'),
 ('cashier','notifications.view'),('waiter','notifications.view')
) AS defaults(role_name,permission_key)
WHERE EXISTS (SELECT 1 FROM pg_enum e JOIN pg_type t ON t.oid=e.enumtypid
              WHERE t.typname='app_role' AND e.enumlabel=defaults.role_name)
ON CONFLICT DO NOTHING;

DROP POLICY IF EXISTS restaurant_tables_branch_select ON public.restaurant_tables;
CREATE POLICY restaurant_tables_branch_select ON public.restaurant_tables
FOR SELECT TO authenticated
USING (
  private.has_permission((select auth.uid()),tenant_id,'tables.view')
  AND private.can_access_branch((select auth.uid()),tenant_id,branch_id)
);

DROP POLICY IF EXISTS restaurant_tables_branch_insert ON public.restaurant_tables;
CREATE POLICY restaurant_tables_branch_insert ON public.restaurant_tables
FOR INSERT TO authenticated
WITH CHECK (
  private.has_permission((select auth.uid()),tenant_id,'tables.manage')
  AND private.can_access_branch((select auth.uid()),tenant_id,branch_id)
);

DROP POLICY IF EXISTS restaurant_tables_branch_update ON public.restaurant_tables;
CREATE POLICY restaurant_tables_branch_update ON public.restaurant_tables
FOR UPDATE TO authenticated
USING (
  private.has_permission((select auth.uid()),tenant_id,'tables.manage')
  AND private.can_access_branch((select auth.uid()),tenant_id,branch_id)
)
WITH CHECK (
  private.has_permission((select auth.uid()),tenant_id,'tables.manage')
  AND private.can_access_branch((select auth.uid()),tenant_id,branch_id)
);

DROP POLICY IF EXISTS restaurant_tables_branch_delete ON public.restaurant_tables;
CREATE POLICY restaurant_tables_branch_delete ON public.restaurant_tables
FOR DELETE TO authenticated
USING (
  private.has_permission((select auth.uid()),tenant_id,'tables.manage')
  AND private.can_access_branch((select auth.uid()),tenant_id,branch_id)
  AND current_sale_id IS NULL
);

CREATE OR REPLACE FUNCTION private.create_pos_order(
  _tenant_id uuid,
  _branch_id uuid,
  _cashier_id uuid,
  _session_id uuid,
  _discount numeric,
  _customer_id uuid,
  _paid_amount numeric,
  _paid_method public.payment_method,
  _items jsonb,
  _order_type text,
  _table_id uuid DEFAULT NULL,
  _delivery_customer_name text DEFAULT NULL,
  _delivery_customer_phone text DEFAULT NULL,
  _delivery_address text DEFAULT NULL,
  _delivery_fee numeric DEFAULT 0
)
RETURNS public.sales
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $$
DECLARE
  v_subtotal numeric(12,2);
  v_tax_rate numeric(5,2);
  v_base_total numeric(12,2);
  v_final_total numeric(12,2);
  v_base_paid numeric(12,2);
  v_extra_paid numeric(12,2);
  v_sale public.sales%ROWTYPE;
  v_table public.restaurant_tables%ROWTYPE;
  v_credit_limit numeric(14,2);
  v_customer_debt numeric(14,2);
BEGIN
  IF auth.uid() IS NULL OR auth.uid() IS DISTINCT FROM _cashier_id THEN
    RAISE EXCEPTION 'Authenticated cashier identity mismatch' USING ERRCODE='42501';
  END IF;
  IF _order_type NOT IN ('dine_in','takeaway','delivery') THEN
    RAISE EXCEPTION 'Invalid order type' USING ERRCODE='22023';
  END IF;
  IF _delivery_fee IS NULL OR _delivery_fee < 0 OR _delivery_fee='NaN'::numeric THEN
    RAISE EXCEPTION 'Invalid delivery fee' USING ERRCODE='22023';
  END IF;

  IF _order_type='delivery' THEN
    IF _table_id IS NOT NULL
       OR nullif(btrim(_delivery_customer_name),'') IS NULL
       OR nullif(btrim(_delivery_customer_phone),'') IS NULL
       OR nullif(btrim(_delivery_address),'') IS NULL
       OR char_length(_delivery_customer_name)>120
       OR char_length(_delivery_customer_phone)>30
       OR char_length(_delivery_address)>500 THEN
      RAISE EXCEPTION 'Delivery requires customer name, phone and address and cannot use a table'
        USING ERRCODE='22023';
    END IF;
  ELSIF _order_type='dine_in' THEN
    IF NOT private.has_permission(auth.uid(),_tenant_id,'tables.view') THEN
      RAISE EXCEPTION 'Permission denied: tables.view' USING ERRCODE='42501';
    END IF;
    IF _table_id IS NULL OR _delivery_fee<>0 THEN
      RAISE EXCEPTION 'Dine-in orders require a table and cannot include a delivery fee'
        USING ERRCODE='22023';
    END IF;
    SELECT * INTO v_table
      FROM public.restaurant_tables
     WHERE id=_table_id AND tenant_id=_tenant_id AND branch_id=_branch_id
       AND status='active'
     FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Selected table is unavailable or belongs to another branch'
        USING ERRCODE='23503';
    END IF;
    IF v_table.current_sale_id IS NOT NULL THEN
      RAISE EXCEPTION 'Selected table is already occupied' USING ERRCODE='55000';
    END IF;
  ELSE
    IF _table_id IS NOT NULL OR _delivery_fee<>0 THEN
      RAISE EXCEPTION 'Takeaway orders cannot use a table or delivery fee'
        USING ERRCODE='22023';
    END IF;
  END IF;

  IF _items IS NULL OR jsonb_typeof(_items) IS DISTINCT FROM 'array'
     OR jsonb_array_length(_items)=0 OR jsonb_array_length(_items)>300 THEN
    RAISE EXCEPTION 'Sale must contain between 1 and 300 items' USING ERRCODE='22023';
  END IF;

  SELECT coalesce(sum(round(p.sale_price * (item->>'quantity')::numeric,2)),0)
    INTO v_subtotal
    FROM jsonb_array_elements(_items) item
    JOIN public.products p ON p.id=(item->>'product_id')::uuid
   WHERE p.tenant_id=_tenant_id AND p.is_active=true;

  SELECT tax_rate INTO v_tax_rate FROM public.tenants WHERE id=_tenant_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Tenant not found' USING ERRCODE='P0002'; END IF;
  IF v_subtotal<=0 THEN RAISE EXCEPTION 'Invalid sale items' USING ERRCODE='22023'; END IF;
  IF coalesce(_discount,0)<0 OR coalesce(_discount,0)>v_subtotal THEN
    RAISE EXCEPTION 'Invalid discount' USING ERRCODE='22023';
  END IF;

  v_base_total := round(greatest(v_subtotal-coalesce(_discount,0),0)
                 + round(greatest(v_subtotal-coalesce(_discount,0),0)*(v_tax_rate/100),2),2);
  v_final_total := v_base_total + _delivery_fee;
  IF _paid_amount IS NULL OR _paid_amount<0 OR _paid_amount>v_final_total THEN
    RAISE EXCEPTION 'Paid amount must be between zero and invoice total' USING ERRCODE='22023';
  END IF;
  IF _customer_id IS NULL AND _paid_amount<>v_final_total THEN
    RAISE EXCEPTION 'Select a customer when any part of the invoice remains unpaid' USING ERRCODE='22023';
  END IF;
  v_base_paid := least(_paid_amount,v_base_total);
  v_extra_paid := greatest(_paid_amount-v_base_total,0);

  v_sale := private.create_sale_with_customer(
    _tenant_id,_branch_id,_cashier_id,_session_id,_discount,_customer_id,
    v_base_paid,_paid_method,_items
  );

  UPDATE public.sales
     SET order_type=_order_type,
         table_id=_table_id,
         delivery_customer_name=CASE WHEN _order_type='delivery' THEN btrim(_delivery_customer_name) ELSE NULL END,
         delivery_customer_phone=CASE WHEN _order_type='delivery' THEN btrim(_delivery_customer_phone) ELSE NULL END,
         delivery_address=CASE WHEN _order_type='delivery' THEN btrim(_delivery_address) ELSE NULL END,
         delivery_fee=_delivery_fee,
         total=v_final_total,
         payment_method=CASE
           WHEN _paid_amount=0 THEN 'credit'::public.payment_method
           WHEN _paid_amount<v_final_total THEN 'mixed'::public.payment_method
           ELSE _paid_method
         END
   WHERE id=v_sale.id
   RETURNING * INTO v_sale;

  IF v_extra_paid>0 THEN
    INSERT INTO public.payments(tenant_id,sale_id,method,amount)
    VALUES (_tenant_id,v_sale.id,_paid_method,v_extra_paid);
  END IF;

  IF _customer_id IS NOT NULL THEN
    SELECT credit_limit INTO v_credit_limit
      FROM public.customers
     WHERE id=_customer_id AND tenant_id=_tenant_id
     FOR UPDATE;
    SELECT coalesce(sum(greatest(
      s.total
      - coalesce((SELECT sum(p.amount) FROM public.payments p WHERE p.sale_id=s.id AND p.tenant_id=s.tenant_id),0)
      - coalesce((SELECT sum(cp.amount) FROM public.customer_payments cp WHERE cp.sale_id=s.id AND cp.tenant_id=s.tenant_id),0)
      - coalesce((SELECT sum(r.total) FROM public.sale_refunds r WHERE r.sale_id=s.id AND r.tenant_id=s.tenant_id),0),0
    )),0)
    INTO v_customer_debt
    FROM public.sales s
    WHERE s.tenant_id=_tenant_id AND s.customer_id=_customer_id AND s.status='completed';
    IF v_customer_debt>v_credit_limit THEN
      RAISE EXCEPTION 'Customer credit limit exceeded after delivery fee' USING ERRCODE='22023';
    END IF;
  END IF;

  IF _order_type='dine_in' THEN
    UPDATE public.restaurant_tables
       SET current_sale_id=v_sale.id,updated_at=now()
     WHERE id=_table_id AND current_sale_id IS NULL;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Selected table was assigned to another order' USING ERRCODE='55000';
    END IF;
  END IF;

  RETURN v_sale;
END;
$$;

REVOKE ALL ON FUNCTION private.create_pos_order(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION private.create_pos_order(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric) TO authenticated;

CREATE OR REPLACE FUNCTION public.create_pos_order(
  _tenant_id uuid,
  _branch_id uuid,
  _cashier_id uuid,
  _session_id uuid,
  _discount numeric,
  _customer_id uuid,
  _paid_amount numeric,
  _paid_method public.payment_method,
  _items jsonb,
  _order_type text,
  _table_id uuid DEFAULT NULL,
  _delivery_customer_name text DEFAULT NULL,
  _delivery_customer_phone text DEFAULT NULL,
  _delivery_address text DEFAULT NULL,
  _delivery_fee numeric DEFAULT 0
)
RETURNS public.sales
LANGUAGE sql
SECURITY INVOKER
SET search_path = pg_catalog, public, private
AS $$
  SELECT private.create_pos_order(
    _tenant_id,_branch_id,_cashier_id,_session_id,_discount,_customer_id,
    _paid_amount,_paid_method,_items,_order_type,_table_id,
    _delivery_customer_name,_delivery_customer_phone,_delivery_address,_delivery_fee
  );
$$;

REVOKE ALL ON FUNCTION public.create_pos_order(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.create_pos_order(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric) TO authenticated;

CREATE OR REPLACE FUNCTION private.release_restaurant_table_on_sale_cancel()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $$
DECLARE
  v_order record;
BEGIN
  IF NEW.status::text <> 'completed' AND OLD.status::text='completed' THEN
    -- Stop any outstanding kitchen ticket before freeing the table.
    FOR v_order IN
      SELECT id,tenant_id,branch_id,status
        FROM public.kitchen_orders
       WHERE sale_id=OLD.id AND status IN ('new','preparing','ready')
       FOR UPDATE
    LOOP
      UPDATE public.kitchen_orders
         SET status='cancelled',updated_at=now(),
             notes=coalesce(notes,'') ||
               CASE WHEN coalesce(notes,'')='' THEN '' ELSE chr(10) END ||
               'أُلغي البيع المرتبط بهذا الطلب'
       WHERE id=v_order.id;
      INSERT INTO public.kitchen_order_events
        (tenant_id,branch_id,kitchen_order_id,actor_id,old_status,new_status,notes)
      VALUES
        (v_order.tenant_id,v_order.branch_id,v_order.id,auth.uid(),
         v_order.status,'cancelled','أُلغي البيع المرتبط بهذا الطلب');
    END LOOP;

    IF OLD.table_id IS NOT NULL THEN
      UPDATE public.restaurant_tables
         SET current_sale_id=NULL,updated_at=now()
       WHERE id=OLD.table_id AND current_sale_id=OLD.id;
    END IF;
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION private.release_restaurant_table_on_sale_cancel() FROM PUBLIC,anon,authenticated;
DROP TRIGGER IF EXISTS trg_release_table_on_sale_cancel ON public.sales;
CREATE TRIGGER trg_release_table_on_sale_cancel
AFTER UPDATE OF status ON public.sales
FOR EACH ROW EXECUTE FUNCTION private.release_restaurant_table_on_sale_cancel();

CREATE OR REPLACE FUNCTION private.close_restaurant_table(_table_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $$
DECLARE
  v_table public.restaurant_tables%ROWTYPE;
BEGIN
  SELECT * INTO v_table FROM public.restaurant_tables WHERE id=_table_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Table not found' USING ERRCODE='P0002'; END IF;
  IF NOT private.has_permission(auth.uid(),v_table.tenant_id,'tables.manage')
     OR NOT private.can_access_branch(auth.uid(),v_table.tenant_id,v_table.branch_id) THEN
    RAISE EXCEPTION 'Permission denied' USING ERRCODE='42501';
  END IF;
  IF v_table.current_sale_id IS NULL THEN RETURN; END IF;
  IF EXISTS (
    SELECT 1 FROM public.sales
     WHERE id=v_table.current_sale_id AND status='completed'
  ) THEN
    IF EXISTS (
      SELECT 1 FROM public.kitchen_orders
       WHERE sale_id=v_table.current_sale_id AND status IN ('new','preparing','ready')
    ) THEN
      RAISE EXCEPTION 'Cannot release a table while its kitchen order is still active'
        USING ERRCODE='55000';
    END IF;
  END IF;
  UPDATE public.restaurant_tables SET current_sale_id=NULL,updated_at=now()
   WHERE id=_table_id AND current_sale_id=v_table.current_sale_id;
END;
$$;
REVOKE ALL ON FUNCTION private.close_restaurant_table(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION private.close_restaurant_table(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.close_restaurant_table(_table_id uuid)
RETURNS void
LANGUAGE sql
SECURITY INVOKER
SET search_path = pg_catalog, public, private
AS $$ SELECT private.close_restaurant_table(_table_id); $$;
REVOKE ALL ON FUNCTION public.close_restaurant_table(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.close_restaurant_table(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION private.notify_branch_when_kitchen_ready()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $$
DECLARE
  v_company_id uuid;
  v_invoice_no integer;
BEGIN
  IF NEW.status='ready' AND OLD.status IS DISTINCT FROM NEW.status THEN
    SELECT company_id INTO v_company_id FROM public.branches
     WHERE id=NEW.branch_id AND tenant_id=NEW.tenant_id;
    SELECT invoice_no INTO v_invoice_no FROM public.sales
     WHERE id=NEW.sale_id AND tenant_id=NEW.tenant_id;
    INSERT INTO public.notifications
      (tenant_id,company_id,audience_type,audience_id,kind,urgency,title,body,payload,created_by)
    VALUES
      (NEW.tenant_id,v_company_id,'branch',NEW.branch_id,'kitchen_order_ready','normal',
       'الطلب جاهز للاستلام',
       'الطلب رقم '||coalesce(v_invoice_no::text,'—')||' أصبح جاهزاً.',
       jsonb_build_object('sale_id',NEW.sale_id,'kitchen_order_id',NEW.id,'invoice_no',v_invoice_no),
       auth.uid());
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION private.notify_branch_when_kitchen_ready() FROM PUBLIC,anon,authenticated;
DROP TRIGGER IF EXISTS trg_notify_branch_kitchen_ready ON public.kitchen_orders;
CREATE TRIGGER trg_notify_branch_kitchen_ready
AFTER UPDATE OF status ON public.kitchen_orders
FOR EACH ROW EXECUTE FUNCTION private.notify_branch_when_kitchen_ready();

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname='supabase_realtime') THEN
    IF NOT EXISTS (SELECT 1 FROM pg_publication_tables WHERE pubname='supabase_realtime'
                   AND schemaname='public' AND tablename='restaurant_tables') THEN
      ALTER PUBLICATION supabase_realtime ADD TABLE public.restaurant_tables;
    END IF;
  END IF;
END $$;

COMMIT;

-- END MIGRATION: 20261120050000_restaurant_tables_pos_order_types.sql

-- SOURCE MIGRATION: 20261120060000_sale_table_name_receipt_snapshot.sql
-- Preserve the table name on the sale as an immutable receipt snapshot.
BEGIN;

ALTER TABLE public.sales
  ADD COLUMN IF NOT EXISTS table_name_snapshot text,
  ADD COLUMN IF NOT EXISTS customer_name_snapshot text,
  ADD COLUMN IF NOT EXISTS customer_phone_snapshot text;

-- A user who can view a sale may see payments attached to that sale
-- without granting access to the customer's unrelated ledger entries.
DROP POLICY IF EXISTS sale_permission_customer_payments_select ON public.customer_payments;
CREATE POLICY sale_permission_customer_payments_select
  ON public.customer_payments
  AS PERMISSIVE
  FOR SELECT TO authenticated
  USING (
    private.has_permission((select auth.uid()),tenant_id,'sales.view')
    AND EXISTS (
      SELECT 1 FROM public.sales s
       WHERE s.id=customer_payments.sale_id
         AND s.tenant_id=customer_payments.tenant_id
         AND private.can_access_branch((select auth.uid()),s.tenant_id,s.branch_id)
    )
  );

CREATE OR REPLACE FUNCTION private.capture_sale_table_name_snapshot()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $$
BEGIN
  IF NEW.table_id IS NULL THEN
    NEW.table_name_snapshot := NULL;
  ELSE
    SELECT t.name INTO NEW.table_name_snapshot
      FROM public.restaurant_tables t
     WHERE t.id=NEW.table_id
       AND t.tenant_id=NEW.tenant_id
       AND t.branch_id=NEW.branch_id;
    IF NEW.table_name_snapshot IS NULL THEN
      RAISE EXCEPTION 'Selected table does not belong to this sale branch'
        USING ERRCODE='23503';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION private.capture_sale_customer_snapshot()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $$
BEGIN
  IF NEW.order_type='delivery' THEN
    NEW.customer_name_snapshot := nullif(btrim(NEW.delivery_customer_name),'');
    NEW.customer_phone_snapshot := nullif(btrim(NEW.delivery_customer_phone),'');
  ELSIF NEW.customer_id IS NOT NULL THEN
    SELECT c.name,c.phone
      INTO NEW.customer_name_snapshot,NEW.customer_phone_snapshot
      FROM public.customers c
     WHERE c.id=NEW.customer_id AND c.tenant_id=NEW.tenant_id;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Customer does not belong to this sale tenant'
        USING ERRCODE='23503';
    END IF;
  ELSE
    NEW.customer_name_snapshot := NULL;
    NEW.customer_phone_snapshot := NULL;
  END IF;
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.capture_sale_customer_snapshot() FROM PUBLIC,anon,authenticated;
DROP TRIGGER IF EXISTS trg_capture_sale_customer_snapshot ON public.sales;
CREATE TRIGGER trg_capture_sale_customer_snapshot
BEFORE INSERT OR UPDATE OF customer_id,order_type,delivery_customer_name,delivery_customer_phone ON public.sales
FOR EACH ROW EXECUTE FUNCTION private.capture_sale_customer_snapshot();

REVOKE ALL ON FUNCTION private.capture_sale_table_name_snapshot() FROM PUBLIC,anon,authenticated;
DROP TRIGGER IF EXISTS trg_capture_sale_table_name_snapshot ON public.sales;
CREATE TRIGGER trg_capture_sale_table_name_snapshot
BEFORE INSERT OR UPDATE OF table_id ON public.sales
FOR EACH ROW EXECUTE FUNCTION private.capture_sale_table_name_snapshot();

COMMIT;

-- END MIGRATION: 20261120060000_sale_table_name_receipt_snapshot.sql

-- SOURCE MIGRATION: 20261121010000_separate_ads_management_permission.sql
-- Separate advertising management from general system settings.
-- Existing company-scope restrictive policies remain authoritative.
BEGIN;

INSERT INTO public.permissions (key, label_ar, label_en, category)
VALUES ('ads.manage', 'إدارة الإعلانات', 'Manage advertising campaigns', 'marketing')
ON CONFLICT (key) DO NOTHING;

-- Preserve the established owner/manager defaults; individual overrides remain supported.
INSERT INTO public.role_permissions (tenant_id, role_kind, builtin_role, permission_key)
SELECT NULL, 'builtin', roles.role_name::public.app_role, 'ads.manage'
FROM (VALUES ('owner'), ('manager')) AS roles(role_name)
ON CONFLICT DO NOTHING;

-- Keep the existing tenant/company permissive boundary while allowing only users
-- who have the dedicated permission to mutate campaigns. The restrictive
-- company-scope policies continue to constrain the target company.
DROP POLICY IF EXISTS "Tenant admins insert marketing campaigns" ON public.marketing_campaigns;
CREATE POLICY "Tenant admins insert marketing campaigns" ON public.marketing_campaigns
FOR INSERT TO authenticated
WITH CHECK (
  private.is_tenant_admin((select auth.uid()), tenant_id)
  OR public.is_super_owner((select auth.uid()))
  OR public.has_permission((select auth.uid()), tenant_id, 'ads.manage')
);

DROP POLICY IF EXISTS "Tenant admins update marketing campaigns" ON public.marketing_campaigns;
CREATE POLICY "Tenant admins update marketing campaigns" ON public.marketing_campaigns
FOR UPDATE TO authenticated
USING (
  private.is_tenant_admin((select auth.uid()), tenant_id)
  OR public.is_super_owner((select auth.uid()))
  OR public.has_permission((select auth.uid()), tenant_id, 'ads.manage')
)
WITH CHECK (
  private.is_tenant_admin((select auth.uid()), tenant_id)
  OR public.is_super_owner((select auth.uid()))
  OR public.has_permission((select auth.uid()), tenant_id, 'ads.manage')
);

DROP POLICY IF EXISTS "Tenant admins delete marketing campaigns" ON public.marketing_campaigns;
CREATE POLICY "Tenant admins delete marketing campaigns" ON public.marketing_campaigns
FOR DELETE TO authenticated
USING (
  private.is_tenant_admin((select auth.uid()), tenant_id)
  OR public.is_super_owner((select auth.uid()))
  OR public.has_permission((select auth.uid()), tenant_id, 'ads.manage')
);

-- Replace only the write gates' legacy settings permission. Do not alter the
-- SELECT scope policy or its tenant/company isolation predicates.
DROP POLICY IF EXISTS company_scope_marketing_campaigns_insert ON public.marketing_campaigns;
CREATE POLICY company_scope_marketing_campaigns_insert ON public.marketing_campaigns
AS RESTRICTIVE FOR INSERT TO authenticated
WITH CHECK (
  public.is_super_owner((select auth.uid()))
  OR EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id=(select auth.uid()) AND ur.tenant_id=marketing_campaigns.tenant_id
      AND ur.role='owner' AND ur.company_id IS NULL
  )
  OR (company_id IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id=(select auth.uid()) AND ur.tenant_id=marketing_campaigns.tenant_id
      AND ur.company_id=marketing_campaigns.company_id AND ur.role IN ('owner','manager')
      AND public.has_permission((select auth.uid()), marketing_campaigns.tenant_id, 'ads.manage')
  ))
);

DROP POLICY IF EXISTS company_scope_marketing_campaigns_update ON public.marketing_campaigns;
CREATE POLICY company_scope_marketing_campaigns_update ON public.marketing_campaigns
AS RESTRICTIVE FOR UPDATE TO authenticated
USING (
  public.is_super_owner((select auth.uid()))
  OR EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id=(select auth.uid()) AND ur.tenant_id=marketing_campaigns.tenant_id
      AND ur.role='owner' AND ur.company_id IS NULL
  )
  OR (company_id IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id=(select auth.uid()) AND ur.tenant_id=marketing_campaigns.tenant_id
      AND ur.company_id=marketing_campaigns.company_id AND ur.role IN ('owner','manager')
      AND public.has_permission((select auth.uid()), marketing_campaigns.tenant_id, 'ads.manage')
  ))
)
WITH CHECK (
  public.is_super_owner((select auth.uid()))
  OR EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id=(select auth.uid()) AND ur.tenant_id=marketing_campaigns.tenant_id
      AND ur.role='owner' AND ur.company_id IS NULL
  )
  OR (company_id IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id=(select auth.uid()) AND ur.tenant_id=marketing_campaigns.tenant_id
      AND ur.company_id=marketing_campaigns.company_id AND ur.role IN ('owner','manager')
      AND public.has_permission((select auth.uid()), marketing_campaigns.tenant_id, 'ads.manage')
  ))
);

DROP POLICY IF EXISTS company_scope_marketing_campaigns_delete ON public.marketing_campaigns;
CREATE POLICY company_scope_marketing_campaigns_delete ON public.marketing_campaigns
AS RESTRICTIVE FOR DELETE TO authenticated
USING (
  public.is_super_owner((select auth.uid()))
  OR EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id=(select auth.uid()) AND ur.tenant_id=marketing_campaigns.tenant_id
      AND ur.role='owner' AND ur.company_id IS NULL
  )
  OR (company_id IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id=(select auth.uid()) AND ur.tenant_id=marketing_campaigns.tenant_id
      AND ur.company_id=marketing_campaigns.company_id AND ur.role IN ('owner','manager')
      AND public.has_permission((select auth.uid()), marketing_campaigns.tenant_id, 'ads.manage')
  ))
);

COMMIT;
-- END MIGRATION: 20261121010000_separate_ads_management_permission.sql

-- SOURCE MIGRATION: 20261121020000_promotional_offers_and_pos_redemptions.sql
-- Stage 9: promotional offers, scoped access, redemption analytics, and POS validation.
BEGIN;

INSERT INTO public.permissions (key, label_ar, label_en, category)
VALUES ('promotions.manage', 'إدارة العروض الترويجية', 'Manage promotional offers', 'marketing')
ON CONFLICT (key) DO NOTHING;

INSERT INTO public.role_permissions (tenant_id, role_kind, builtin_role, permission_key)
SELECT NULL, 'builtin', roles.role_name::public.app_role, 'promotions.manage'
FROM (VALUES ('owner'), ('manager')) AS roles(role_name)
ON CONFLICT DO NOTHING;

CREATE TABLE IF NOT EXISTS public.promotional_offers (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id uuid NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  company_id uuid REFERENCES public.companies(id) ON DELETE RESTRICT,
  branch_id uuid REFERENCES public.branches(id) ON DELETE RESTRICT,
  name text NOT NULL CHECK (char_length(btrim(name)) BETWEEN 2 AND 120),
  description text NOT NULL DEFAULT '' CHECK (char_length(description) <= 500),
  offer_type text NOT NULL CHECK (offer_type IN ('percentage','fixed','buy_x_get_y')),
  discount_value numeric(12,2) NOT NULL DEFAULT 0 CHECK (discount_value >= 0),
  minimum_subtotal numeric(12,2) NOT NULL DEFAULT 0 CHECK (minimum_subtotal >= 0),
  max_discount numeric(12,2) CHECK (max_discount IS NULL OR max_discount > 0),
  product_id uuid REFERENCES public.products(id) ON DELETE RESTRICT,
  reward_product_id uuid REFERENCES public.products(id) ON DELETE RESTRICT,
  buy_quantity integer NOT NULL DEFAULT 1 CHECK (buy_quantity > 0),
  get_quantity integer NOT NULL DEFAULT 1 CHECK (get_quantity > 0),
  starts_at timestamptz,
  ends_at timestamptz,
  usage_limit integer CHECK (usage_limit IS NULL OR usage_limit > 0),
  status text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft','active','paused','archived')),
  created_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT promotional_offer_dates_valid CHECK (starts_at IS NULL OR ends_at IS NULL OR ends_at > starts_at),
  CONSTRAINT promotional_offer_value_valid CHECK (
    (offer_type = 'percentage' AND discount_value > 0 AND discount_value <= 100)
    OR (offer_type = 'fixed' AND discount_value > 0)
    OR (offer_type = 'buy_x_get_y' AND product_id IS NOT NULL)
  )
);

CREATE INDEX IF NOT EXISTS promotional_offers_tenant_status_idx
  ON public.promotional_offers(tenant_id, status, starts_at, ends_at);
CREATE INDEX IF NOT EXISTS promotional_offers_company_branch_idx
  ON public.promotional_offers(tenant_id, company_id, branch_id, status);
CREATE INDEX IF NOT EXISTS promotional_offers_product_idx
  ON public.promotional_offers(product_id) WHERE product_id IS NOT NULL;

CREATE TABLE IF NOT EXISTS public.promotion_redemptions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id uuid NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  company_id uuid REFERENCES public.companies(id) ON DELETE RESTRICT,
  promotion_id uuid NOT NULL REFERENCES public.promotional_offers(id) ON DELETE RESTRICT,
  sale_id uuid NOT NULL REFERENCES public.sales(id) ON DELETE RESTRICT,
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  discount_amount numeric(12,2) NOT NULL CHECK (discount_amount > 0),
  redeemed_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT promotion_redemptions_one_offer_per_sale UNIQUE (sale_id)
);
CREATE INDEX IF NOT EXISTS promotion_redemptions_tenant_promotion_idx
  ON public.promotion_redemptions(tenant_id, promotion_id, created_at DESC);
CREATE INDEX IF NOT EXISTS promotion_redemptions_tenant_branch_idx
  ON public.promotion_redemptions(tenant_id, branch_id, created_at DESC);

CREATE OR REPLACE FUNCTION private.validate_promotional_offer_scope()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
DECLARE
  v_branch_company uuid;
BEGIN
  IF NEW.branch_id IS NOT NULL THEN
    SELECT b.company_id INTO v_branch_company
    FROM public.branches b
    WHERE b.id=NEW.branch_id AND b.tenant_id=NEW.tenant_id;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Promotion branch must belong to the selected tenant' USING ERRCODE='23503';
    END IF;
    IF NEW.company_id IS NULL THEN NEW.company_id := v_branch_company; END IF;
    IF NEW.company_id IS DISTINCT FROM v_branch_company THEN
      RAISE EXCEPTION 'Promotion company must match its branch company' USING ERRCODE='23514';
    END IF;
  END IF;

  IF NEW.company_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.companies c WHERE c.id=NEW.company_id AND c.tenant_id=NEW.tenant_id
  ) THEN
    RAISE EXCEPTION 'Promotion company must belong to the selected tenant' USING ERRCODE='23503';
  END IF;

  IF NEW.product_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.products p WHERE p.id=NEW.product_id AND p.tenant_id=NEW.tenant_id
  ) THEN
    RAISE EXCEPTION 'Promotion product must belong to the selected tenant' USING ERRCODE='23503';
  END IF;
  IF NEW.reward_product_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.products p WHERE p.id=NEW.reward_product_id AND p.tenant_id=NEW.tenant_id
  ) THEN
    RAISE EXCEPTION 'Promotion reward product must belong to the selected tenant' USING ERRCODE='23503';
  END IF;
  IF NEW.offer_type='buy_x_get_y' AND NEW.product_id IS NULL THEN
    RAISE EXCEPTION 'Buy X Get Y offers require a qualifying product' USING ERRCODE='23514';
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION private.validate_promotional_offer_scope() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS trg_validate_promotional_offer_scope ON public.promotional_offers;
CREATE TRIGGER trg_validate_promotional_offer_scope
BEFORE INSERT OR UPDATE ON public.promotional_offers
FOR EACH ROW EXECUTE FUNCTION private.validate_promotional_offer_scope();

DROP TRIGGER IF EXISTS trg_promotional_offers_updated_at ON public.promotional_offers;
CREATE TRIGGER trg_promotional_offers_updated_at
BEFORE UPDATE ON public.promotional_offers
FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

ALTER TABLE public.promotional_offers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.promotion_redemptions ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Tenant members read promotional offers" ON public.promotional_offers;
CREATE POLICY "Tenant members read promotional offers" ON public.promotional_offers
FOR SELECT TO authenticated
USING (
  public.is_super_owner((select auth.uid()))
  OR (
    private.is_tenant_member((select auth.uid()), tenant_id)
    AND (company_id IS NULL OR private.is_company_member(tenant_id, company_id))
    AND (branch_id IS NULL OR private.can_access_branch((select auth.uid()), tenant_id, branch_id))
  )
);

DROP POLICY IF EXISTS "Promotion managers insert offers" ON public.promotional_offers;
CREATE POLICY "Promotion managers insert offers" ON public.promotional_offers
FOR INSERT TO authenticated
WITH CHECK (
  public.is_super_owner((select auth.uid()))
  OR EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id=(select auth.uid()) AND ur.tenant_id=promotional_offers.tenant_id
      AND ur.role='owner' AND ur.company_id IS NULL
  )
  OR (
    company_id IS NOT NULL
    AND public.has_permission((select auth.uid()), tenant_id, 'promotions.manage')
    AND EXISTS (
      SELECT 1 FROM public.user_roles ur
      WHERE ur.user_id=(select auth.uid()) AND ur.tenant_id=promotional_offers.tenant_id
        AND ur.company_id=promotional_offers.company_id AND ur.role IN ('owner','manager')
    )
    AND (branch_id IS NULL OR private.can_access_branch((select auth.uid()), tenant_id, branch_id))
  )
);

DROP POLICY IF EXISTS "Promotion managers update offers" ON public.promotional_offers;
CREATE POLICY "Promotion managers update offers" ON public.promotional_offers
FOR UPDATE TO authenticated
USING (
  public.is_super_owner((select auth.uid()))
  OR EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id=(select auth.uid()) AND ur.tenant_id=promotional_offers.tenant_id
      AND ur.role='owner' AND ur.company_id IS NULL
  )
  OR (
    company_id IS NOT NULL
    AND public.has_permission((select auth.uid()), tenant_id, 'promotions.manage')
    AND EXISTS (
      SELECT 1 FROM public.user_roles ur
      WHERE ur.user_id=(select auth.uid()) AND ur.tenant_id=promotional_offers.tenant_id
        AND ur.company_id=promotional_offers.company_id AND ur.role IN ('owner','manager')
    )
    AND (branch_id IS NULL OR private.can_access_branch((select auth.uid()), tenant_id, branch_id))
  )
)
WITH CHECK (
  public.is_super_owner((select auth.uid()))
  OR EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id=(select auth.uid()) AND ur.tenant_id=promotional_offers.tenant_id
      AND ur.role='owner' AND ur.company_id IS NULL
  )
  OR (
    company_id IS NOT NULL
    AND public.has_permission((select auth.uid()), tenant_id, 'promotions.manage')
    AND EXISTS (
      SELECT 1 FROM public.user_roles ur
      WHERE ur.user_id=(select auth.uid()) AND ur.tenant_id=promotional_offers.tenant_id
        AND ur.company_id=promotional_offers.company_id AND ur.role IN ('owner','manager')
    )
    AND (branch_id IS NULL OR private.can_access_branch((select auth.uid()), tenant_id, branch_id))
  )
);

DROP POLICY IF EXISTS "Promotion managers delete offers" ON public.promotional_offers;
CREATE POLICY "Promotion managers delete offers" ON public.promotional_offers
FOR DELETE TO authenticated
USING (
  public.is_super_owner((select auth.uid()))
  OR EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id=(select auth.uid()) AND ur.tenant_id=promotional_offers.tenant_id
      AND ur.role='owner' AND ur.company_id IS NULL
  )
  OR (
    company_id IS NOT NULL
    AND public.has_permission((select auth.uid()), tenant_id, 'promotions.manage')
    AND EXISTS (
      SELECT 1 FROM public.user_roles ur
      WHERE ur.user_id=(select auth.uid()) AND ur.tenant_id=promotional_offers.tenant_id
        AND ur.company_id=promotional_offers.company_id AND ur.role IN ('owner','manager')
    )
    AND (branch_id IS NULL OR private.can_access_branch((select auth.uid()), tenant_id, branch_id))
  )
);

DROP POLICY IF EXISTS "Promotion managers read redemptions" ON public.promotion_redemptions;
CREATE POLICY "Promotion managers read redemptions" ON public.promotion_redemptions
FOR SELECT TO authenticated
USING (
  public.is_super_owner((select auth.uid()))
  OR (
    private.is_tenant_member((select auth.uid()), tenant_id)
    AND (company_id IS NULL OR private.is_company_member(tenant_id, company_id))
    AND private.can_access_branch((select auth.uid()), tenant_id, branch_id)
  )
);

-- POS redemption is validated server-side. The existing 15-argument POS RPC stays
-- untouched for backward compatibility; this overload adds an optional offer ID.
CREATE OR REPLACE FUNCTION private.create_pos_order_with_promotion(
  _tenant_id uuid,
  _branch_id uuid,
  _cashier_id uuid,
  _session_id uuid,
  _discount numeric,
  _customer_id uuid,
  _paid_amount numeric,
  _paid_method public.payment_method,
  _items jsonb,
  _order_type text,
  _table_id uuid,
  _delivery_customer_name text,
  _delivery_customer_phone text,
  _delivery_address text,
  _delivery_fee numeric,
  _promotion_id uuid
)
RETURNS public.sales
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
DECLARE
  v_offer public.promotional_offers%ROWTYPE;
  v_sale public.sales%ROWTYPE;
  v_branch_company uuid;
  v_subtotal numeric(12,2);
  v_eligible_subtotal numeric(12,2);
  v_buy_qty integer := 0;
  v_reward_qty integer := 0;
  v_free_qty integer := 0;
  v_reward_price numeric(12,2) := 0;
  v_promo_discount numeric(12,2) := 0;
  v_total_discount numeric(12,2);
  v_usage_count bigint;
BEGIN
  IF _promotion_id IS NULL THEN
    RETURN private.create_pos_order(
      _tenant_id,_branch_id,_cashier_id,_session_id,_discount,_customer_id,
      _paid_amount,_paid_method,_items,_order_type,_table_id,
      _delivery_customer_name,_delivery_customer_phone,_delivery_address,_delivery_fee
    );
  END IF;

  IF auth.uid() IS NULL OR auth.uid() IS DISTINCT FROM _cashier_id THEN
    RAISE EXCEPTION 'Authenticated cashier identity mismatch' USING ERRCODE='42501';
  END IF;
  IF NOT private.can_access_branch(auth.uid(), _tenant_id, _branch_id) THEN
    RAISE EXCEPTION 'Branch access denied' USING ERRCODE='42501';
  END IF;
  IF _items IS NULL OR jsonb_typeof(_items) IS DISTINCT FROM 'array'
     OR jsonb_array_length(_items)=0 OR jsonb_array_length(_items)>300 THEN
    RAISE EXCEPTION 'Sale must contain between 1 and 300 items' USING ERRCODE='22023';
  END IF;

  SELECT b.company_id INTO v_branch_company
  FROM public.branches b
  WHERE b.id=_branch_id AND b.tenant_id=_tenant_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Branch not found' USING ERRCODE='23503'; END IF;

  SELECT * INTO v_offer
  FROM public.promotional_offers po
  WHERE po.id=_promotion_id
    AND po.tenant_id=_tenant_id
    AND po.status='active'
    AND (po.starts_at IS NULL OR po.starts_at<=now())
    AND (po.ends_at IS NULL OR po.ends_at>now())
    AND (po.branch_id IS NULL OR po.branch_id=_branch_id)
    AND (po.company_id IS NULL OR po.company_id=v_branch_company)
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Promotion is not active or is outside this branch scope' USING ERRCODE='42501'; END IF;

  IF v_offer.usage_limit IS NOT NULL THEN
    SELECT count(*) INTO v_usage_count FROM public.promotion_redemptions pr
    WHERE pr.promotion_id=v_offer.id;
    IF v_usage_count >= v_offer.usage_limit THEN
      RAISE EXCEPTION 'Promotion usage limit has been reached' USING ERRCODE='22023';
    END IF;
  END IF;

  SELECT coalesce(sum(round(p.sale_price * (item->>'quantity')::numeric,2)),0)
  INTO v_subtotal
  FROM jsonb_array_elements(_items) item
  JOIN public.products p ON p.id=(item->>'product_id')::uuid
  WHERE p.tenant_id=_tenant_id AND p.is_active=true;

  SELECT coalesce(sum(round(p.sale_price * (item->>'quantity')::numeric,2)),0)
  INTO v_eligible_subtotal
  FROM jsonb_array_elements(_items) item
  JOIN public.products p ON p.id=(item->>'product_id')::uuid
  WHERE p.tenant_id=_tenant_id AND p.is_active=true
    AND (v_offer.product_id IS NULL OR p.id=v_offer.product_id);

  IF v_subtotal<=0 OR v_eligible_subtotal<=0 THEN
    RAISE EXCEPTION 'Promotion does not apply to the current cart' USING ERRCODE='22023';
  END IF;
  IF v_subtotal < v_offer.minimum_subtotal THEN
    RAISE EXCEPTION 'Cart does not meet the promotion minimum subtotal' USING ERRCODE='22023';
  END IF;

  IF v_offer.offer_type='percentage' THEN
    v_promo_discount := round(v_eligible_subtotal * v_offer.discount_value / 100, 2);
  ELSIF v_offer.offer_type='fixed' THEN
    v_promo_discount := least(v_eligible_subtotal, v_offer.discount_value);
  ELSE
    SELECT coalesce(sum((item->>'quantity')::integer),0) INTO v_buy_qty
    FROM jsonb_array_elements(_items) item
    WHERE (item->>'product_id')::uuid=v_offer.product_id;
    SELECT coalesce(sum((item->>'quantity')::integer),0) INTO v_reward_qty
    FROM jsonb_array_elements(_items) item
    WHERE (item->>'product_id')::uuid=coalesce(v_offer.reward_product_id,v_offer.product_id);
    v_free_qty := least(v_reward_qty, (v_buy_qty / v_offer.buy_quantity) * v_offer.get_quantity);
    SELECT p.sale_price INTO v_reward_price
    FROM public.products p
    WHERE p.id=coalesce(v_offer.reward_product_id,v_offer.product_id)
      AND p.tenant_id=_tenant_id AND p.is_active=true;
    v_promo_discount := round(v_free_qty * coalesce(v_reward_price,0),2);
  END IF;

  IF v_offer.max_discount IS NOT NULL THEN
    v_promo_discount := least(v_promo_discount, v_offer.max_discount);
  END IF;
  v_total_discount := coalesce(_discount,0) + v_promo_discount;
  IF v_promo_discount<=0 OR v_total_discount>v_subtotal THEN
    RAISE EXCEPTION 'Promotion discount is invalid for this cart' USING ERRCODE='22023';
  END IF;

  v_sale := private.create_pos_order(
    _tenant_id,_branch_id,_cashier_id,_session_id,v_total_discount,_customer_id,
    _paid_amount,_paid_method,_items,_order_type,_table_id,
    _delivery_customer_name,_delivery_customer_phone,_delivery_address,_delivery_fee
  );

  INSERT INTO public.promotion_redemptions
    (tenant_id,company_id,promotion_id,sale_id,branch_id,discount_amount,redeemed_by)
  VALUES
    (_tenant_id,v_offer.company_id,v_offer.id,v_sale.id,_branch_id,v_promo_discount,_cashier_id);

  RETURN v_sale;
END;
$function$;

REVOKE ALL ON FUNCTION private.create_pos_order_with_promotion(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.create_pos_order_with_promotion(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid) TO authenticated;

-- Exposed RPC remains SECURITY INVOKER, matching the repository's private-wrapper security model.
CREATE OR REPLACE FUNCTION public.create_pos_order(
  _tenant_id uuid,
  _branch_id uuid,
  _cashier_id uuid,
  _session_id uuid,
  _discount numeric,
  _customer_id uuid,
  _paid_amount numeric,
  _paid_method public.payment_method,
  _items jsonb,
  _order_type text,
  _table_id uuid,
  _delivery_customer_name text,
  _delivery_customer_phone text,
  _delivery_address text,
  _delivery_fee numeric,
  _promotion_id uuid
)
RETURNS public.sales
LANGUAGE sql
SECURITY INVOKER
SET search_path = pg_catalog, public, private
AS $function$
  SELECT private.create_pos_order_with_promotion(
    _tenant_id,_branch_id,_cashier_id,_session_id,_discount,_customer_id,
    _paid_amount,_paid_method,_items,_order_type,_table_id,
    _delivery_customer_name,_delivery_customer_phone,_delivery_address,_delivery_fee,_promotion_id
  );
$function$;

REVOKE ALL ON FUNCTION public.create_pos_order(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_pos_order(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid) TO authenticated;

COMMIT;
-- END MIGRATION: 20261121020000_promotional_offers_and_pos_redemptions.sql

-- SOURCE MIGRATION: 20261121025000_promotions_read_permission_scope.sql
-- Restrict offer visibility to active eligible offers for staff and allow scoped custom roles with promotions.manage.
BEGIN;

DROP POLICY IF EXISTS "Tenant members read promotional offers" ON public.promotional_offers;
CREATE POLICY "Tenant members read promotional offers" ON public.promotional_offers
FOR SELECT TO authenticated
USING (
  public.is_super_owner((select auth.uid()))
  OR (
    private.is_tenant_member((select auth.uid()), tenant_id)
    AND (
      company_id IS NULL
      OR private.is_company_member(tenant_id, company_id)
      OR (branch_id IS NOT NULL AND private.can_access_branch((select auth.uid()), tenant_id, branch_id))
    )
    AND (branch_id IS NULL OR private.can_access_branch((select auth.uid()), tenant_id, branch_id))
    AND (
      public.has_permission((select auth.uid()), tenant_id, 'promotions.manage')
      OR (
        status='active'
        AND (starts_at IS NULL OR starts_at<=now())
        AND (ends_at IS NULL OR ends_at>now())
      )
    )
  )
);

-- Keep tenant owners as full managers; company- or branch-scoped custom roles
-- can manage offers only when the dedicated permission is explicitly granted.
DROP POLICY IF EXISTS "Promotion managers insert offers" ON public.promotional_offers;
CREATE POLICY "Promotion managers insert offers" ON public.promotional_offers
FOR INSERT TO authenticated
WITH CHECK (
  public.is_super_owner((select auth.uid()))
  OR EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id=(select auth.uid()) AND ur.tenant_id=promotional_offers.tenant_id
      AND ur.role='owner' AND ur.company_id IS NULL
  )
  OR (
    company_id IS NULL AND branch_id IS NULL
    AND public.has_permission((select auth.uid()), tenant_id, 'promotions.manage')
    AND EXISTS (
      SELECT 1 FROM public.user_roles ur
      WHERE ur.user_id=(select auth.uid()) AND ur.tenant_id=promotional_offers.tenant_id
        AND ur.company_id IS NULL
    )
  )
  OR (
    company_id IS NOT NULL
    AND public.has_permission((select auth.uid()), tenant_id, 'promotions.manage')
    AND (
      private.is_company_member(tenant_id, company_id)
      OR (branch_id IS NOT NULL AND private.can_access_branch((select auth.uid()), tenant_id, branch_id))
    )
    AND (branch_id IS NULL OR private.can_access_branch((select auth.uid()), tenant_id, branch_id))
  )
);

DROP POLICY IF EXISTS "Promotion managers update offers" ON public.promotional_offers;
CREATE POLICY "Promotion managers update offers" ON public.promotional_offers
FOR UPDATE TO authenticated
USING (
  public.is_super_owner((select auth.uid()))
  OR EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id=(select auth.uid()) AND ur.tenant_id=promotional_offers.tenant_id
      AND ur.role='owner' AND ur.company_id IS NULL
  )
  OR (
    company_id IS NULL AND branch_id IS NULL
    AND public.has_permission((select auth.uid()), tenant_id, 'promotions.manage')
    AND EXISTS (
      SELECT 1 FROM public.user_roles ur
      WHERE ur.user_id=(select auth.uid()) AND ur.tenant_id=promotional_offers.tenant_id
        AND ur.company_id IS NULL
    )
  )
  OR (
    company_id IS NOT NULL
    AND public.has_permission((select auth.uid()), tenant_id, 'promotions.manage')
    AND (
      private.is_company_member(tenant_id, company_id)
      OR (branch_id IS NOT NULL AND private.can_access_branch((select auth.uid()), tenant_id, branch_id))
    )
    AND (branch_id IS NULL OR private.can_access_branch((select auth.uid()), tenant_id, branch_id))
  )
)
WITH CHECK (
  public.is_super_owner((select auth.uid()))
  OR EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id=(select auth.uid()) AND ur.tenant_id=promotional_offers.tenant_id
      AND ur.role='owner' AND ur.company_id IS NULL
  )
  OR (
    company_id IS NULL AND branch_id IS NULL
    AND public.has_permission((select auth.uid()), tenant_id, 'promotions.manage')
    AND EXISTS (
      SELECT 1 FROM public.user_roles ur
      WHERE ur.user_id=(select auth.uid()) AND ur.tenant_id=promotional_offers.tenant_id
        AND ur.company_id IS NULL
    )
  )
  OR (
    company_id IS NOT NULL
    AND public.has_permission((select auth.uid()), tenant_id, 'promotions.manage')
    AND (
      private.is_company_member(tenant_id, company_id)
      OR (branch_id IS NOT NULL AND private.can_access_branch((select auth.uid()), tenant_id, branch_id))
    )
    AND (branch_id IS NULL OR private.can_access_branch((select auth.uid()), tenant_id, branch_id))
  )
);

DROP POLICY IF EXISTS "Promotion managers delete offers" ON public.promotional_offers;
CREATE POLICY "Promotion managers delete offers" ON public.promotional_offers
FOR DELETE TO authenticated
USING (
  public.is_super_owner((select auth.uid()))
  OR EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id=(select auth.uid()) AND ur.tenant_id=promotional_offers.tenant_id
      AND ur.role='owner' AND ur.company_id IS NULL
  )
  OR (
    company_id IS NULL AND branch_id IS NULL
    AND public.has_permission((select auth.uid()), tenant_id, 'promotions.manage')
    AND EXISTS (
      SELECT 1 FROM public.user_roles ur
      WHERE ur.user_id=(select auth.uid()) AND ur.tenant_id=promotional_offers.tenant_id
        AND ur.company_id IS NULL
    )
  )
  OR (
    company_id IS NOT NULL
    AND public.has_permission((select auth.uid()), tenant_id, 'promotions.manage')
    AND (
      private.is_company_member(tenant_id, company_id)
      OR (branch_id IS NOT NULL AND private.can_access_branch((select auth.uid()), tenant_id, branch_id))
    )
    AND (branch_id IS NULL OR private.can_access_branch((select auth.uid()), tenant_id, branch_id))
  )
);

DROP POLICY IF EXISTS "Promotion managers read redemptions" ON public.promotion_redemptions;
CREATE POLICY "Promotion managers read redemptions" ON public.promotion_redemptions
FOR SELECT TO authenticated
USING (
  public.is_super_owner((select auth.uid()))
  OR (
    private.is_tenant_member((select auth.uid()), tenant_id)
    AND public.has_permission((select auth.uid()), tenant_id, 'promotions.manage')
    AND (
      company_id IS NULL
      OR private.is_company_member(tenant_id, company_id)
      OR private.can_access_branch((select auth.uid()), tenant_id, branch_id)
    )
    AND private.can_access_branch((select auth.uid()), tenant_id, branch_id)
  )
);

COMMIT;


-- END MIGRATION: 20261121025000_promotions_read_permission_scope.sql

-- SOURCE MIGRATION: 20261121030000_notification_deep_links.sql
-- Stage 10: safe internal notification deep links and actionable kitchen alerts.
BEGIN;

ALTER TABLE public.notifications
  ADD COLUMN IF NOT EXISTS action_path text,
  ADD COLUMN IF NOT EXISTS action_label text;

DO $migration$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname='notifications_action_path_internal_check'
      AND conrelid='public.notifications'::regclass
  ) THEN
    ALTER TABLE public.notifications
      ADD CONSTRAINT notifications_action_path_internal_check
      CHECK (
        action_path IS NULL OR (
          char_length(action_path) BETWEEN 1 AND 400
          AND action_path LIKE '/%'
          AND action_path NOT LIKE '//%'
          AND action_path !~* '^[a-z][a-z0-9+.-]*:'
          AND position(chr(92) in action_path)=0
          AND position(chr(10) in action_path)=0
          AND position(chr(13) in action_path)=0
          AND action_path !~ '[[:cntrl:]]'
        )
      );
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname='notifications_action_label_length_check'
      AND conrelid='public.notifications'::regclass
  ) THEN
    ALTER TABLE public.notifications
      ADD CONSTRAINT notifications_action_label_length_check
      CHECK (action_label IS NULL OR char_length(btrim(action_label)) BETWEEN 1 AND 60);
  END IF;
END
$migration$;

CREATE INDEX IF NOT EXISTS notifications_tenant_action_created_idx
  ON public.notifications(tenant_id, created_at DESC)
  WHERE action_path IS NOT NULL;

-- Backfill a safe internal destination for existing kitchen-ready alerts.
UPDATE public.notifications
SET action_path='/kitchen',
    action_label='فتح شاشة المطبخ'
WHERE kind='kitchen_order_ready'
  AND action_path IS NULL
  AND payload ? 'kitchen_order_id';

-- Keep the existing event trigger and payload contract, adding a permission-guarded deep link.
CREATE OR REPLACE FUNCTION private.notify_branch_when_kitchen_ready()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
DECLARE
  v_company_id uuid;
  v_invoice_no integer;
BEGIN
  IF NEW.status='ready' AND OLD.status IS DISTINCT FROM NEW.status THEN
    SELECT company_id INTO v_company_id FROM public.branches
     WHERE id=NEW.branch_id AND tenant_id=NEW.tenant_id;
    SELECT invoice_no INTO v_invoice_no FROM public.sales
     WHERE id=NEW.sale_id AND tenant_id=NEW.tenant_id;
    INSERT INTO public.notifications
      (tenant_id,company_id,audience_type,audience_id,kind,urgency,title,body,payload,action_path,action_label,created_by)
    VALUES
      (NEW.tenant_id,v_company_id,'branch',NEW.branch_id,'kitchen_order_ready','normal',
       'الطلب جاهز للاستلام',
       'الطلب رقم '||coalesce(v_invoice_no::text,'—')||' أصبح جاهزاً.',
       jsonb_build_object('sale_id',NEW.sale_id,'kitchen_order_id',NEW.id,'invoice_no',v_invoice_no),
       '/kitchen','فتح شاشة المطبخ',auth.uid());
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION private.notify_branch_when_kitchen_ready() FROM PUBLIC,anon,authenticated;

COMMIT;
-- END MIGRATION: 20261121030000_notification_deep_links.sql

-- SOURCE MIGRATION: 20261121040000_reconcile_ads_campaign_write_permissions.sql
-- Reconcile campaign write permissions with the dedicated ads.manage capability.
-- The company-scope restrictive policies remain the final row boundary.
BEGIN;

DROP POLICY IF EXISTS "Tenant admins insert marketing campaigns" ON public.marketing_campaigns;
CREATE POLICY "Tenant admins insert marketing campaigns"
ON public.marketing_campaigns FOR INSERT TO authenticated
WITH CHECK (
  private.is_tenant_admin((select auth.uid()), tenant_id)
  OR public.is_super_owner((select auth.uid()))
  OR public.has_permission((select auth.uid()), tenant_id, 'ads.manage')
);

DROP POLICY IF EXISTS "Tenant admins update marketing campaigns" ON public.marketing_campaigns;
CREATE POLICY "Tenant admins update marketing campaigns"
ON public.marketing_campaigns FOR UPDATE TO authenticated
USING (
  private.is_tenant_admin((select auth.uid()), tenant_id)
  OR public.is_super_owner((select auth.uid()))
  OR public.has_permission((select auth.uid()), tenant_id, 'ads.manage')
)
WITH CHECK (
  private.is_tenant_admin((select auth.uid()), tenant_id)
  OR public.is_super_owner((select auth.uid()))
  OR public.has_permission((select auth.uid()), tenant_id, 'ads.manage')
);

DROP POLICY IF EXISTS "Tenant admins delete marketing campaigns" ON public.marketing_campaigns;
CREATE POLICY "Tenant admins delete marketing campaigns"
ON public.marketing_campaigns FOR DELETE TO authenticated
USING (
  private.is_tenant_admin((select auth.uid()), tenant_id)
  OR public.is_super_owner((select auth.uid()))
  OR public.has_permission((select auth.uid()), tenant_id, 'ads.manage')
);

DROP POLICY IF EXISTS company_scope_marketing_campaigns_insert ON public.marketing_campaigns;
CREATE POLICY company_scope_marketing_campaigns_insert
ON public.marketing_campaigns AS RESTRICTIVE FOR INSERT TO authenticated
WITH CHECK (
  public.is_super_owner((select auth.uid()))
  OR EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id=(select auth.uid())
      AND ur.tenant_id=marketing_campaigns.tenant_id
      AND ur.role='owner' AND ur.company_id IS NULL
  )
  OR (
    company_id IS NOT NULL
    AND EXISTS (
      SELECT 1 FROM public.user_roles ur
      WHERE ur.user_id=(select auth.uid())
        AND ur.tenant_id=marketing_campaigns.tenant_id
        AND ur.company_id=marketing_campaigns.company_id
        AND ur.role IN ('owner','manager')
        AND public.has_permission((select auth.uid()), marketing_campaigns.tenant_id, 'ads.manage')
    )
  )
);

DROP POLICY IF EXISTS company_scope_marketing_campaigns_update ON public.marketing_campaigns;
CREATE POLICY company_scope_marketing_campaigns_update
ON public.marketing_campaigns AS RESTRICTIVE FOR UPDATE TO authenticated
USING (
  public.is_super_owner((select auth.uid()))
  OR EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id=(select auth.uid())
      AND ur.tenant_id=marketing_campaigns.tenant_id
      AND ur.role='owner' AND ur.company_id IS NULL
  )
  OR (
    company_id IS NOT NULL
    AND EXISTS (
      SELECT 1 FROM public.user_roles ur
      WHERE ur.user_id=(select auth.uid())
        AND ur.tenant_id=marketing_campaigns.tenant_id
        AND ur.company_id=marketing_campaigns.company_id
        AND ur.role IN ('owner','manager')
        AND public.has_permission((select auth.uid()), marketing_campaigns.tenant_id, 'ads.manage')
    )
  )
)
WITH CHECK (
  public.is_super_owner((select auth.uid()))
  OR EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id=(select auth.uid())
      AND ur.tenant_id=marketing_campaigns.tenant_id
      AND ur.role='owner' AND ur.company_id IS NULL
  )
  OR (
    company_id IS NOT NULL
    AND EXISTS (
      SELECT 1 FROM public.user_roles ur
      WHERE ur.user_id=(select auth.uid())
        AND ur.tenant_id=marketing_campaigns.tenant_id
        AND ur.company_id=marketing_campaigns.company_id
        AND ur.role IN ('owner','manager')
        AND public.has_permission((select auth.uid()), marketing_campaigns.tenant_id, 'ads.manage')
    )
  )
);

DROP POLICY IF EXISTS company_scope_marketing_campaigns_delete ON public.marketing_campaigns;
CREATE POLICY company_scope_marketing_campaigns_delete
ON public.marketing_campaigns AS RESTRICTIVE FOR DELETE TO authenticated
USING (
  public.is_super_owner((select auth.uid()))
  OR EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id=(select auth.uid())
      AND ur.tenant_id=marketing_campaigns.tenant_id
      AND ur.role='owner' AND ur.company_id IS NULL
  )
  OR (
    company_id IS NOT NULL
    AND EXISTS (
      SELECT 1 FROM public.user_roles ur
      WHERE ur.user_id=(select auth.uid())
        AND ur.tenant_id=marketing_campaigns.tenant_id
        AND ur.company_id=marketing_campaigns.company_id
        AND ur.role IN ('owner','manager')
        AND public.has_permission((select auth.uid()), marketing_campaigns.tenant_id, 'ads.manage')
    )
  )
);

COMMIT;
-- END MIGRATION: 20261121040000_reconcile_ads_campaign_write_permissions.sql

-- SOURCE MIGRATION: 20261122010000_stage15_fk_index_and_security_regression_guards.sql
-- Stage 15: cover the remaining foreign-key lookup paths reported by
-- Supabase's performance advisor. These indexes do not alter data or access
-- policies; they reduce parent-row delete/update checks and scoped joins.
BEGIN;

CREATE INDEX IF NOT EXISTS idx_kitchen_order_events_actor_id_fk
  ON public.kitchen_order_events (actor_id);
CREATE INDEX IF NOT EXISTS idx_kitchen_order_events_branch_id_fk
  ON public.kitchen_order_events (branch_id);
CREATE INDEX IF NOT EXISTS idx_kitchen_order_events_tenant_id_fk
  ON public.kitchen_order_events (tenant_id);
CREATE INDEX IF NOT EXISTS idx_kitchen_orders_branch_id_fk
  ON public.kitchen_orders (branch_id);
CREATE INDEX IF NOT EXISTS idx_leave_requests_rejected_by_fk
  ON public.leave_requests (rejected_by);
CREATE INDEX IF NOT EXISTS idx_restaurant_tables_branch_id_fk
  ON public.restaurant_tables (branch_id);
CREATE INDEX IF NOT EXISTS idx_sales_table_id_fk
  ON public.sales (table_id);

COMMIT;
-- END MIGRATION: 20261122010000_stage15_fk_index_and_security_regression_guards.sql

-- SOURCE MIGRATION: 20261122030000_pos_cashier_access_credentials.sql
-- Per-user POS passphrase storage. Credentials are accessible only to trusted server-side service-role code.
BEGIN;

CREATE TABLE IF NOT EXISTS public.pos_access_credentials (
  tenant_id uuid NOT NULL,
  user_id uuid NOT NULL,
  password_salt text NOT NULL,
  password_hash text NOT NULL,
  failed_attempts integer NOT NULL DEFAULT 0 CHECK (failed_attempts BETWEEN 0 AND 5),
  locked_until timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT pos_access_credentials_pkey PRIMARY KEY (tenant_id, user_id),
  CONSTRAINT pos_access_credentials_tenant_fkey FOREIGN KEY (tenant_id) REFERENCES public.tenants(id) ON DELETE CASCADE,
  CONSTRAINT pos_access_credentials_user_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE
);

ALTER TABLE public.pos_access_credentials ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.pos_access_credentials FORCE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.pos_access_credentials FROM PUBLIC, anon, authenticated;
GRANT ALL ON TABLE public.pos_access_credentials TO service_role;

COMMENT ON TABLE public.pos_access_credentials IS
  'Server-only scrypt hashes for each user POS passphrase; never expose credentials through client-side queries.';

COMMIT;
-- END MIGRATION: 20261122030000_pos_cashier_access_credentials.sql

-- SOURCE MIGRATION: 20261122040000_grant_promotions_api_access_and_fk_indexes.sql
-- Grant the authenticated app role the minimum table privileges required by the RLS policies.
-- POS credentials remain service-role-only.
BEGIN;

REVOKE ALL ON TABLE public.promotional_offers, public.promotion_redemptions
  FROM PUBLIC, anon;

GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.promotional_offers
  TO authenticated;
GRANT SELECT ON TABLE public.promotion_redemptions
  TO authenticated;

-- Cover foreign-key lookups reported by Supabase's performance advisor.
CREATE INDEX IF NOT EXISTS idx_pos_access_credentials_user_id_fk
  ON public.pos_access_credentials (user_id);
CREATE INDEX IF NOT EXISTS idx_promotion_redemptions_branch_id_fk
  ON public.promotion_redemptions (branch_id);
CREATE INDEX IF NOT EXISTS idx_promotion_redemptions_company_id_fk
  ON public.promotion_redemptions (company_id);
CREATE INDEX IF NOT EXISTS idx_promotion_redemptions_promotion_id_fk
  ON public.promotion_redemptions (promotion_id);
CREATE INDEX IF NOT EXISTS idx_promotion_redemptions_redeemed_by_fk
  ON public.promotion_redemptions (redeemed_by);
CREATE INDEX IF NOT EXISTS idx_promotional_offers_branch_id_fk
  ON public.promotional_offers (branch_id);
CREATE INDEX IF NOT EXISTS idx_promotional_offers_company_id_fk
  ON public.promotional_offers (company_id);
CREATE INDEX IF NOT EXISTS idx_promotional_offers_created_by_fk
  ON public.promotional_offers (created_by);
CREATE INDEX IF NOT EXISTS idx_promotional_offers_reward_product_id_fk
  ON public.promotional_offers (reward_product_id);

COMMIT;
-- END MIGRATION: 20261122040000_grant_promotions_api_access_and_fk_indexes.sql

-- SOURCE MIGRATION: 20261124010000_marketing_campaign_analytics.sql
-- Record deduplicated, authenticated campaign engagement without trusting client counters.
-- Events are unique per campaign, viewer, event type and UTC day. Raw events are not
-- directly readable or writable by application roles; managers receive aggregates
-- through a scope-checked RPC.
BEGIN;

CREATE TABLE IF NOT EXISTS public.marketing_campaign_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id uuid NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  company_id uuid REFERENCES public.companies(id) ON DELETE RESTRICT,
  campaign_id uuid NOT NULL REFERENCES public.marketing_campaigns(id) ON DELETE CASCADE,
  actor_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  event_type text NOT NULL CHECK (event_type IN ('impression', 'click')),
  event_day date NOT NULL DEFAULT ((now() AT TIME ZONE 'UTC')::date),
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT marketing_campaign_events_daily_unique
    UNIQUE (campaign_id, actor_id, event_type, event_day)
);

CREATE INDEX IF NOT EXISTS marketing_campaign_events_tenant_campaign_idx
  ON public.marketing_campaign_events(tenant_id, campaign_id, event_type, event_day);

ALTER TABLE public.marketing_campaign_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.marketing_campaign_events FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.marketing_campaign_events TO service_role;

CREATE OR REPLACE FUNCTION public.record_marketing_campaign_event(
  _campaign_id uuid,
  _event_type text
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_campaign public.marketing_campaigns%ROWTYPE;
  v_allowed boolean := false;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501';
  END IF;
  IF _event_type NOT IN ('impression', 'click') THEN
    RAISE EXCEPTION 'Unsupported campaign event' USING ERRCODE='22023';
  END IF;

  SELECT * INTO v_campaign
  FROM public.marketing_campaigns mc
  WHERE mc.id = _campaign_id
    AND mc.status = 'active'
    AND (mc.starts_at IS NULL OR mc.starts_at <= now())
    AND (mc.ends_at IS NULL OR mc.ends_at > now());

  IF NOT FOUND THEN
    RETURN false;
  END IF;

  v_allowed :=
    public.is_super_owner(v_uid)
    OR EXISTS (
      SELECT 1 FROM public.user_roles ur
      WHERE ur.user_id = v_uid AND ur.tenant_id = v_campaign.tenant_id
        AND ur.role = 'owner' AND ur.company_id IS NULL
    )
    OR (
      v_campaign.company_id IS NOT NULL
      AND (
        EXISTS (
          SELECT 1 FROM public.user_roles ur
          WHERE ur.user_id = v_uid AND ur.tenant_id = v_campaign.tenant_id
            AND ur.company_id = v_campaign.company_id
        )
        OR EXISTS (
          SELECT 1 FROM public.user_roles ur
          JOIN public.branches b ON b.id = ur.branch_id AND b.tenant_id = ur.tenant_id
          WHERE ur.user_id = v_uid AND ur.tenant_id = v_campaign.tenant_id
            AND b.company_id = v_campaign.company_id
            AND (ur.company_id IS NULL OR ur.company_id = b.company_id)
        )
        OR EXISTS (
          SELECT 1 FROM public.user_roles ur
          JOIN public.departments d ON d.id = ur.department_id AND d.tenant_id = ur.tenant_id
          WHERE ur.user_id = v_uid AND ur.tenant_id = v_campaign.tenant_id
            AND d.company_id = v_campaign.company_id
            AND (ur.company_id IS NULL OR ur.company_id = d.company_id)
        )
      )
    )
    OR (
      v_campaign.company_id IS NULL
      AND (
        v_campaign.created_by IS NULL
        OR EXISTS (SELECT 1 FROM public.super_owners so WHERE so.user_id = v_campaign.created_by)
        OR EXISTS (
          SELECT 1 FROM public.user_roles creator
          WHERE creator.user_id = v_campaign.created_by
            AND creator.tenant_id = v_campaign.tenant_id
            AND creator.role = 'owner' AND creator.company_id IS NULL
        )
      )
      AND private.is_tenant_member(v_uid, v_campaign.tenant_id)
    );

  IF NOT v_allowed THEN
    RAISE EXCEPTION 'Campaign is outside the authenticated user scope' USING ERRCODE='42501';
  END IF;

  INSERT INTO public.marketing_campaign_events
    (tenant_id, company_id, campaign_id, actor_id, event_type)
  VALUES
    (v_campaign.tenant_id, v_campaign.company_id, v_campaign.id, v_uid, _event_type)
  ON CONFLICT ON CONSTRAINT marketing_campaign_events_daily_unique DO NOTHING;

  RETURN FOUND;
END;
$function$;

REVOKE ALL ON FUNCTION public.record_marketing_campaign_event(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.record_marketing_campaign_event(uuid, text) TO authenticated;

CREATE OR REPLACE FUNCTION public.get_marketing_campaign_analytics(_tenant_id uuid)
RETURNS TABLE (
  campaign_id uuid,
  impressions bigint,
  clicks bigint
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_company_id uuid;
  v_is_super boolean;
  v_is_tenant_owner boolean;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501';
  END IF;

  v_is_super := public.is_super_owner(v_uid);
  v_is_tenant_owner := EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id = v_uid AND ur.tenant_id = _tenant_id
      AND ur.role = 'owner' AND ur.company_id IS NULL
  );
  SELECT ur.company_id INTO v_company_id
  FROM public.user_roles ur
  WHERE ur.user_id = v_uid AND ur.tenant_id = _tenant_id
    AND ur.company_id IS NOT NULL
    AND ur.role IN ('owner','manager')
  ORDER BY ur.company_id
  LIMIT 1;

  IF NOT v_is_super AND NOT v_is_tenant_owner
     AND (v_company_id IS NULL OR NOT public.has_permission(v_uid, _tenant_id, 'ads.manage')) THEN
    RAISE EXCEPTION 'Not authorized to view campaign analytics' USING ERRCODE='42501';
  END IF;

  RETURN QUERY
  SELECT mc.id,
    count(e.id) FILTER (WHERE e.event_type = 'impression')::bigint,
    count(e.id) FILTER (WHERE e.event_type = 'click')::bigint
  FROM public.marketing_campaigns mc
  LEFT JOIN public.marketing_campaign_events e
    ON e.campaign_id = mc.id AND e.tenant_id = mc.tenant_id
  WHERE mc.tenant_id = _tenant_id
    AND (
      v_is_super OR v_is_tenant_owner
      OR mc.company_id = v_company_id
    )
  GROUP BY mc.id;
END;
$function$;

REVOKE ALL ON FUNCTION public.get_marketing_campaign_analytics(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_marketing_campaign_analytics(uuid) TO authenticated;

COMMIT;
-- END MIGRATION: 20261124010000_marketing_campaign_analytics.sql

-- SOURCE MIGRATION: 20261124020000_restore_marketing_campaign_write_grants.sql
-- Restore the minimum Data API write privileges for marketing campaigns.
-- Row-level security and the existing permissive/restrictive company policies
-- remain authoritative for every authenticated INSERT, UPDATE, and DELETE.
BEGIN;

GRANT INSERT, UPDATE, DELETE ON TABLE public.marketing_campaigns TO authenticated;

COMMIT;
-- END MIGRATION: 20261124020000_restore_marketing_campaign_write_grants.sql

-- SOURCE MIGRATION: 20261124021000_marketing_campaign_events_fk_indexes.sql
-- Add direct indexes for campaign analytics foreign-key maintenance and joins.
BEGIN;

CREATE INDEX IF NOT EXISTS marketing_campaign_events_actor_id_idx
  ON public.marketing_campaign_events (actor_id);

CREATE INDEX IF NOT EXISTS marketing_campaign_events_company_id_idx
  ON public.marketing_campaign_events (company_id);

COMMIT;
-- END MIGRATION: 20261124021000_marketing_campaign_events_fk_indexes.sql

-- SOURCE MIGRATION: 20261124151227_move_marketing_analytics_to_private_wrappers.sql
-- Keep the existing marketing analytics RPC names stable while moving their
-- privileged implementations out of the exposed public API schema.
-- Public RPCs become SECURITY INVOKER wrappers; private implementations retain
-- their original auth.uid(), company-scope and tenant-scope checks.
BEGIN;

CREATE SCHEMA IF NOT EXISTS private;
GRANT USAGE ON SCHEMA private TO authenticated, service_role;

ALTER FUNCTION public.record_marketing_campaign_event(uuid, text)
  SET SCHEMA private;
ALTER FUNCTION public.get_marketing_campaign_analytics(uuid)
  SET SCHEMA private;

REVOKE ALL ON FUNCTION private.record_marketing_campaign_event(uuid, text)
  FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION private.get_marketing_campaign_analytics(uuid)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.record_marketing_campaign_event(uuid, text)
  TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.get_marketing_campaign_analytics(uuid)
  TO authenticated, service_role;

CREATE FUNCTION public.record_marketing_campaign_event(
  _campaign_id uuid,
  _event_type text
)
RETURNS boolean
LANGUAGE sql
SECURITY INVOKER
SET search_path = pg_catalog, public, private
AS $function$
  SELECT private.record_marketing_campaign_event(_campaign_id, _event_type);
$function$;

CREATE FUNCTION public.get_marketing_campaign_analytics(_tenant_id uuid)
RETURNS TABLE (
  campaign_id uuid,
  impressions bigint,
  clicks bigint
)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = pg_catalog, public, private
AS $function$
  SELECT *
  FROM private.get_marketing_campaign_analytics(_tenant_id);
$function$;

REVOKE ALL ON FUNCTION public.record_marketing_campaign_event(uuid, text)
  FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.get_marketing_campaign_analytics(uuid)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.record_marketing_campaign_event(uuid, text)
  TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.get_marketing_campaign_analytics(uuid)
  TO authenticated, service_role;

COMMIT;
-- END MIGRATION: 20261124151227_move_marketing_analytics_to_private_wrappers.sql

-- SOURCE MIGRATION: 20261125000100_offline_sync_kitchen_idempotency.sql
-- Offline idempotency for kitchen workflow updates only.
-- Financial, payment, invoice and inventory ledger RPCs remain online-only.
CREATE TABLE IF NOT EXISTS private.kitchen_order_sync_requests (
  tenant_id uuid NOT NULL,
  actor_id uuid NOT NULL,
  idempotency_key uuid NOT NULL,
  order_id uuid NOT NULL,
  new_status text NOT NULL,
  notes text,
  result jsonb,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT kitchen_order_sync_requests_pkey
    PRIMARY KEY (tenant_id, actor_id, idempotency_key)
);

ALTER TABLE private.kitchen_order_sync_requests ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE private.kitchen_order_sync_requests FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.set_kitchen_order_status_idempotent(
  _expected_actor_id uuid,
  _expected_tenant_id uuid,
  _expected_branch_id uuid,
  _order_id uuid,
  _new_status text,
  _notes text,
  _idempotency_key uuid
)
RETURNS public.kitchen_orders
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'private', 'pg_temp'
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_order public.kitchen_orders%ROWTYPE;
  v_updated public.kitchen_orders%ROWTYPE;
  v_existing private.kitchen_order_sync_requests%ROWTYPE;
  v_inserted integer := 0;
  v_valid_transition boolean := false;
BEGIN
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501';
  END IF;
  IF _expected_actor_id IS DISTINCT FROM v_actor THEN
    RAISE EXCEPTION 'Queued actor no longer matches the authenticated session' USING ERRCODE='42501';
  END IF;
  IF _expected_tenant_id IS NULL OR _expected_branch_id IS NULL
     OR _order_id IS NULL OR _idempotency_key IS NULL
     OR _new_status IS NULL OR _new_status NOT IN ('preparing','ready','delivered','cancelled')
     OR length(_notes) > 1000 THEN
    RAISE EXCEPTION 'Invalid kitchen sync request' USING ERRCODE='22023';
  END IF;

  SELECT * INTO v_order
  FROM public.kitchen_orders
  WHERE id=_order_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Kitchen order not found' USING ERRCODE='P0002';
  END IF;

  IF v_order.tenant_id IS DISTINCT FROM _expected_tenant_id
     OR v_order.branch_id IS DISTINCT FROM _expected_branch_id THEN
    RAISE EXCEPTION 'Kitchen order scope no longer matches the queued tenant and branch' USING ERRCODE='42501';
  END IF;

  -- Authorization is re-evaluated at replay time; queued scope is never trusted.
  IF NOT private.has_permission(v_actor,v_order.tenant_id,'kitchen.manage')
     OR NOT private.can_access_branch(v_actor,v_order.tenant_id,v_order.branch_id) THEN
    RAISE EXCEPTION 'Permission denied for this kitchen order' USING ERRCODE='42501';
  END IF;

  INSERT INTO private.kitchen_order_sync_requests
    (tenant_id,actor_id,idempotency_key,order_id,new_status,notes)
  VALUES
    (v_order.tenant_id,v_actor,_idempotency_key,_order_id,_new_status,_notes)
  ON CONFLICT (tenant_id,actor_id,idempotency_key) DO NOTHING;

  GET DIAGNOSTICS v_inserted = ROW_COUNT;

  IF v_inserted = 0 THEN
    SELECT * INTO v_existing
    FROM private.kitchen_order_sync_requests
    WHERE tenant_id=v_order.tenant_id
      AND actor_id=v_actor
      AND idempotency_key=_idempotency_key
    FOR UPDATE;

    IF NOT FOUND
       OR v_existing.order_id IS DISTINCT FROM _order_id
       OR v_existing.new_status IS DISTINCT FROM _new_status
       OR v_existing.notes IS DISTINCT FROM _notes THEN
      RAISE EXCEPTION 'Idempotency key reused with a different kitchen request' USING ERRCODE='22023';
    END IF;
    IF v_existing.result IS NULL THEN
      RAISE EXCEPTION 'Previous kitchen request has no committed result; retry safely' USING ERRCODE='40001';
    END IF;
    RETURN jsonb_populate_record(NULL::public.kitchen_orders,v_existing.result);
  END IF;

  v_valid_transition :=
    (v_order.status='new' AND _new_status IN ('preparing','cancelled'))
    OR (v_order.status='preparing' AND _new_status IN ('ready','cancelled'))
    OR (v_order.status='ready' AND _new_status='delivered');

  IF NOT v_valid_transition THEN
    RAISE EXCEPTION 'Kitchen order changed or transition is invalid: % -> %',v_order.status,_new_status
      USING ERRCODE='40001';
  END IF;

  UPDATE public.kitchen_orders
  SET status=_new_status,
      notes=CASE WHEN _notes IS NULL THEN notes ELSE left(_notes,1000) END,
      ready_at=CASE WHEN _new_status='ready' THEN now() ELSE ready_at END,
      delivered_at=CASE WHEN _new_status='delivered' THEN now() ELSE delivered_at END,
      updated_at=now()
  WHERE id=_order_id
  RETURNING * INTO v_updated;

  INSERT INTO public.kitchen_order_events
    (tenant_id,branch_id,kitchen_order_id,actor_id,old_status,new_status,notes)
  VALUES
    (v_order.tenant_id,v_order.branch_id,v_order.id,v_actor,v_order.status,_new_status,_notes);

  UPDATE private.kitchen_order_sync_requests
  SET result=to_jsonb(v_updated)
  WHERE tenant_id=v_order.tenant_id
    AND actor_id=v_actor
    AND idempotency_key=_idempotency_key;

  RETURN v_updated;
END;
$function$;

REVOKE ALL ON FUNCTION private.set_kitchen_order_status_idempotent(uuid,uuid,uuid,uuid,text,text,uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.set_kitchen_order_status_idempotent(uuid,uuid,uuid,uuid,text,text,uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.set_kitchen_order_status_idempotent(
  _expected_actor_id uuid,
  _expected_tenant_id uuid,
  _expected_branch_id uuid,
  _order_id uuid,
  _new_status text,
  _notes text,
  _idempotency_key uuid
)
RETURNS public.kitchen_orders
LANGUAGE sql
SECURITY INVOKER
SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
  SELECT private.set_kitchen_order_status_idempotent(
    _expected_actor_id,_expected_tenant_id,_expected_branch_id,_order_id,_new_status,_notes,_idempotency_key
  );
$function$;

REVOKE ALL ON FUNCTION public.set_kitchen_order_status_idempotent(uuid,uuid,uuid,uuid,text,text,uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_kitchen_order_status_idempotent(uuid,uuid,uuid,uuid,text,text,uuid) TO authenticated;

-- SOURCE MIGRATION: 20261125010000_granular_section_action_permissions.sql
-- Granular permissions for marketing actions and HR print operations.
-- Existing manage/view grants are copied so current built-in and custom roles
-- retain their effective access. No account, role, or business data is deleted.
BEGIN;

INSERT INTO public.permissions (key, label_ar, label_en, category)
VALUES
  ('ads.view', 'عرض الإعلانات', 'View advertising campaigns', 'marketing'),
  ('ads.create', 'إضافة إعلان', 'Create advertising campaigns', 'marketing'),
  ('ads.edit', 'تعديل إعلان', 'Edit advertising campaigns', 'marketing'),
  ('ads.delete', 'حذف إعلان', 'Delete advertising campaigns', 'marketing'),
  ('ads.approve', 'اعتماد وتفعيل إعلان', 'Approve advertising campaigns', 'marketing'),
  ('promotions.view', 'عرض العروض الترويجية', 'View promotional offers', 'marketing'),
  ('promotions.create', 'إضافة عرض ترويجي', 'Create promotional offers', 'marketing'),
  ('promotions.edit', 'تعديل عرض ترويجي', 'Edit promotional offers', 'marketing'),
  ('promotions.delete', 'حذف عرض ترويجي', 'Delete promotional offers', 'marketing'),
  ('promotions.approve', 'اعتماد وتفعيل عرض', 'Approve promotional offers', 'marketing'),
  ('hr.attendance.print', 'طباعة كشف الحضور', 'Print attendance reports', 'operations'),
  ('hr.leaves.print', 'طباعة كشف الإجازات', 'Print leave reports', 'operations'),
  ('hr.payroll.print', 'طباعة كشف الرواتب', 'Print payroll reports', 'operations')
ON CONFLICT (key) DO NOTHING;

-- Preserve existing marketing management grants. HR print permissions are deliberately
-- not derived from view permissions because viewing sensitive HR data must not imply
-- permission to produce printable copies.
WITH permission_map(new_key, legacy_key) AS (
  VALUES
    ('ads.view', 'ads.manage'),
    ('ads.create', 'ads.manage'),
    ('ads.edit', 'ads.manage'),
    ('ads.delete', 'ads.manage'),
    ('ads.approve', 'ads.manage'),
    ('promotions.view', 'promotions.manage'),
    ('promotions.create', 'promotions.manage'),
    ('promotions.edit', 'promotions.manage'),
    ('promotions.delete', 'promotions.manage'),
    ('promotions.approve', 'promotions.manage')
)
INSERT INTO public.role_permissions
  (tenant_id, role_kind, builtin_role, custom_role_id, permission_key)
SELECT rp.tenant_id, rp.role_kind, rp.builtin_role, rp.custom_role_id, pm.new_key
FROM public.role_permissions rp
JOIN permission_map pm ON pm.legacy_key = rp.permission_key
ON CONFLICT DO NOTHING;

-- Campaign read/write permissions are restrictive, so existing tenant/company
-- scope policies remain in force and cannot be widened by these action grants.
DROP POLICY IF EXISTS permission_gate_marketing_campaigns_select ON public.marketing_campaigns;
CREATE POLICY permission_gate_marketing_campaigns_select
ON public.marketing_campaigns AS RESTRICTIVE FOR SELECT TO authenticated
USING (public.has_permission((select auth.uid()), tenant_id, 'ads.view'));

DROP POLICY IF EXISTS permission_gate_marketing_campaigns_insert ON public.marketing_campaigns;
CREATE POLICY permission_gate_marketing_campaigns_insert
ON public.marketing_campaigns AS RESTRICTIVE FOR INSERT TO authenticated
WITH CHECK (public.has_permission((select auth.uid()), tenant_id, 'ads.create'));

DROP POLICY IF EXISTS permission_gate_marketing_campaigns_update ON public.marketing_campaigns;
CREATE POLICY permission_gate_marketing_campaigns_update
ON public.marketing_campaigns AS RESTRICTIVE FOR UPDATE TO authenticated
USING (
  public.has_permission((select auth.uid()), tenant_id, 'ads.edit')
  OR public.has_permission((select auth.uid()), tenant_id, 'ads.approve')
)
WITH CHECK (
  public.has_permission((select auth.uid()), tenant_id, 'ads.edit')
  OR public.has_permission((select auth.uid()), tenant_id, 'ads.approve')
);

DROP POLICY IF EXISTS permission_gate_marketing_campaigns_delete ON public.marketing_campaigns;
CREATE POLICY permission_gate_marketing_campaigns_delete
ON public.marketing_campaigns AS RESTRICTIVE FOR DELETE TO authenticated
USING (public.has_permission((select auth.uid()), tenant_id, 'ads.delete'));

DROP POLICY IF EXISTS permission_gate_promotional_offers_select ON public.promotional_offers;
CREATE POLICY permission_gate_promotional_offers_select
ON public.promotional_offers AS RESTRICTIVE FOR SELECT TO authenticated
USING (public.has_permission((select auth.uid()), tenant_id, 'promotions.view'));

DROP POLICY IF EXISTS permission_gate_promotional_offers_insert ON public.promotional_offers;
CREATE POLICY permission_gate_promotional_offers_insert
ON public.promotional_offers AS RESTRICTIVE FOR INSERT TO authenticated
WITH CHECK (public.has_permission((select auth.uid()), tenant_id, 'promotions.create'));

DROP POLICY IF EXISTS permission_gate_promotional_offers_update ON public.promotional_offers;
CREATE POLICY permission_gate_promotional_offers_update
ON public.promotional_offers AS RESTRICTIVE FOR UPDATE TO authenticated
USING (
  public.has_permission((select auth.uid()), tenant_id, 'promotions.edit')
  OR public.has_permission((select auth.uid()), tenant_id, 'promotions.approve')
)
WITH CHECK (
  public.has_permission((select auth.uid()), tenant_id, 'promotions.edit')
  OR public.has_permission((select auth.uid()), tenant_id, 'promotions.approve')
);

DROP POLICY IF EXISTS permission_gate_promotional_offers_delete ON public.promotional_offers;
CREATE POLICY permission_gate_promotional_offers_delete
ON public.promotional_offers AS RESTRICTIVE FOR DELETE TO authenticated
USING (public.has_permission((select auth.uid()), tenant_id, 'promotions.delete'));

-- RLS UPDATE policies cannot distinguish a status transition from a content
-- edit. These invoker triggers enforce the matching capability as a second
-- database-side check without using SECURITY DEFINER or bypassing RLS.
CREATE OR REPLACE FUNCTION private.enforce_marketing_campaign_action_permission()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
  END IF;

  IF TG_OP = 'INSERT' THEN
    IF NOT (public.has_permission(auth.uid(), NEW.tenant_id, 'ads.create') OR public.has_permission(auth.uid(), NEW.tenant_id, 'ads.manage')) THEN
      RAISE EXCEPTION 'Permission denied: ads.create' USING ERRCODE = '42501';
    END IF;
    RETURN NEW;
  ELSIF TG_OP = 'UPDATE' THEN
    IF (to_jsonb(NEW) - 'status' - 'updated_at') IS DISTINCT FROM (to_jsonb(OLD) - 'status' - 'updated_at')
       AND NOT (public.has_permission(auth.uid(), NEW.tenant_id, 'ads.edit') OR public.has_permission(auth.uid(), NEW.tenant_id, 'ads.manage')) THEN
      RAISE EXCEPTION 'Permission denied: ads.edit' USING ERRCODE = '42501';
    END IF;
    IF NEW.status IS DISTINCT FROM OLD.status
       AND NOT (public.has_permission(auth.uid(), NEW.tenant_id, 'ads.approve') OR public.has_permission(auth.uid(), NEW.tenant_id, 'ads.manage')) THEN
      RAISE EXCEPTION 'Permission denied: ads.approve' USING ERRCODE = '42501';
    END IF;
    RETURN NEW;
  ELSIF TG_OP = 'DELETE' THEN
    IF NOT (public.has_permission(auth.uid(), OLD.tenant_id, 'ads.delete') OR public.has_permission(auth.uid(), OLD.tenant_id, 'ads.manage')) THEN
      RAISE EXCEPTION 'Permission denied: ads.delete' USING ERRCODE = '42501';
    END IF;
    RETURN OLD;
  END IF;
  RETURN NULL;
END;
$function$;

CREATE OR REPLACE FUNCTION private.enforce_promotional_offer_action_permission()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
  END IF;

  IF TG_OP = 'INSERT' THEN
    IF NOT (public.has_permission(auth.uid(), NEW.tenant_id, 'promotions.create') OR public.has_permission(auth.uid(), NEW.tenant_id, 'promotions.manage')) THEN
      RAISE EXCEPTION 'Permission denied: promotions.create' USING ERRCODE = '42501';
    END IF;
    RETURN NEW;
  ELSIF TG_OP = 'UPDATE' THEN
    IF (to_jsonb(NEW) - 'status' - 'updated_at') IS DISTINCT FROM (to_jsonb(OLD) - 'status' - 'updated_at')
       AND NOT (public.has_permission(auth.uid(), NEW.tenant_id, 'promotions.edit') OR public.has_permission(auth.uid(), NEW.tenant_id, 'promotions.manage')) THEN
      RAISE EXCEPTION 'Permission denied: promotions.edit' USING ERRCODE = '42501';
    END IF;
    IF NEW.status IS DISTINCT FROM OLD.status
       AND NOT (public.has_permission(auth.uid(), NEW.tenant_id, 'promotions.approve') OR public.has_permission(auth.uid(), NEW.tenant_id, 'promotions.manage')) THEN
      RAISE EXCEPTION 'Permission denied: promotions.approve' USING ERRCODE = '42501';
    END IF;
    RETURN NEW;
  ELSIF TG_OP = 'DELETE' THEN
    IF NOT (public.has_permission(auth.uid(), OLD.tenant_id, 'promotions.delete') OR public.has_permission(auth.uid(), OLD.tenant_id, 'promotions.manage')) THEN
      RAISE EXCEPTION 'Permission denied: promotions.delete' USING ERRCODE = '42501';
    END IF;
    RETURN OLD;
  END IF;
  RETURN NULL;
END;
$function$;

REVOKE ALL ON FUNCTION private.enforce_marketing_campaign_action_permission() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION private.enforce_promotional_offer_action_permission() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.enforce_marketing_campaign_action_permission() TO authenticated;
GRANT EXECUTE ON FUNCTION private.enforce_promotional_offer_action_permission() TO authenticated;

DROP TRIGGER IF EXISTS trg_marketing_campaign_action_permission ON public.marketing_campaigns;
CREATE TRIGGER trg_marketing_campaign_action_permission
BEFORE INSERT OR UPDATE OR DELETE ON public.marketing_campaigns
FOR EACH ROW EXECUTE FUNCTION private.enforce_marketing_campaign_action_permission();

DROP TRIGGER IF EXISTS trg_promotional_offer_action_permission ON public.promotional_offers;
CREATE TRIGGER trg_promotional_offer_action_permission
BEFORE INSERT OR UPDATE OR DELETE ON public.promotional_offers
FOR EACH ROW EXECUTE FUNCTION private.enforce_promotional_offer_action_permission();

COMMIT;
-- END MIGRATION: 20261125010000_granular_section_action_permissions.sql

-- SOURCE MIGRATION: 20261125020000_granular_marketing_rls_alignment.sql
-- Complete action-level authorization for marketing data.
-- Legacy manage permissions remain valid; company/branch scope is not widened.
BEGIN;

-- Campaigns remain readable to eligible dashboard/POS users under the existing
-- tenant/company SELECT policies. ads.view controls the management route, not
-- visibility of active campaigns used by the rest of the application.
DROP POLICY IF EXISTS permission_gate_marketing_campaigns_select ON public.marketing_campaigns;

DROP POLICY IF EXISTS permission_gate_marketing_campaigns_insert ON public.marketing_campaigns;
CREATE POLICY permission_gate_marketing_campaigns_insert
ON public.marketing_campaigns AS RESTRICTIVE FOR INSERT TO authenticated
WITH CHECK (
  public.has_permission((select auth.uid()), tenant_id, 'ads.create')
  OR public.has_permission((select auth.uid()), tenant_id, 'ads.manage')
);

DROP POLICY IF EXISTS permission_gate_marketing_campaigns_update ON public.marketing_campaigns;
CREATE POLICY permission_gate_marketing_campaigns_update
ON public.marketing_campaigns AS RESTRICTIVE FOR UPDATE TO authenticated
USING (
  public.has_permission((select auth.uid()), tenant_id, 'ads.edit')
  OR public.has_permission((select auth.uid()), tenant_id, 'ads.approve')
  OR public.has_permission((select auth.uid()), tenant_id, 'ads.manage')
)
WITH CHECK (
  public.has_permission((select auth.uid()), tenant_id, 'ads.edit')
  OR public.has_permission((select auth.uid()), tenant_id, 'ads.approve')
  OR public.has_permission((select auth.uid()), tenant_id, 'ads.manage')
);

DROP POLICY IF EXISTS permission_gate_marketing_campaigns_delete ON public.marketing_campaigns;
CREATE POLICY permission_gate_marketing_campaigns_delete
ON public.marketing_campaigns AS RESTRICTIVE FOR DELETE TO authenticated
USING (
  public.has_permission((select auth.uid()), tenant_id, 'ads.delete')
  OR public.has_permission((select auth.uid()), tenant_id, 'ads.manage')
);

-- Company/branch row boundary remains restrictive and independent of action grants.
DROP POLICY IF EXISTS company_scope_marketing_campaigns_insert ON public.marketing_campaigns;
CREATE POLICY company_scope_marketing_campaigns_insert
ON public.marketing_campaigns AS RESTRICTIVE FOR INSERT TO authenticated
WITH CHECK (
  public.is_super_owner((select auth.uid()))
  OR EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id=(select auth.uid()) AND ur.tenant_id=marketing_campaigns.tenant_id
      AND ur.role='owner' AND ur.company_id IS NULL
  )
  OR (company_id IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id=(select auth.uid()) AND ur.tenant_id=marketing_campaigns.tenant_id
      AND ur.company_id=marketing_campaigns.company_id AND ur.role IN ('owner','manager')
      AND (public.has_permission((select auth.uid()), marketing_campaigns.tenant_id, 'ads.create')
        OR public.has_permission((select auth.uid()), marketing_campaigns.tenant_id, 'ads.manage'))
  ))
);

DROP POLICY IF EXISTS company_scope_marketing_campaigns_update ON public.marketing_campaigns;
CREATE POLICY company_scope_marketing_campaigns_update
ON public.marketing_campaigns AS RESTRICTIVE FOR UPDATE TO authenticated
USING (
  public.is_super_owner((select auth.uid()))
  OR EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id=(select auth.uid()) AND ur.tenant_id=marketing_campaigns.tenant_id
      AND ur.role='owner' AND ur.company_id IS NULL
  )
  OR (company_id IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id=(select auth.uid()) AND ur.tenant_id=marketing_campaigns.tenant_id
      AND ur.company_id=marketing_campaigns.company_id AND ur.role IN ('owner','manager')
      AND (public.has_permission((select auth.uid()), marketing_campaigns.tenant_id, 'ads.edit')
        OR public.has_permission((select auth.uid()), marketing_campaigns.tenant_id, 'ads.approve')
        OR public.has_permission((select auth.uid()), marketing_campaigns.tenant_id, 'ads.manage'))
  ))
)
WITH CHECK (
  public.is_super_owner((select auth.uid()))
  OR EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id=(select auth.uid()) AND ur.tenant_id=marketing_campaigns.tenant_id
      AND ur.role='owner' AND ur.company_id IS NULL
  )
  OR (company_id IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id=(select auth.uid()) AND ur.tenant_id=marketing_campaigns.tenant_id
      AND ur.company_id=marketing_campaigns.company_id AND ur.role IN ('owner','manager')
      AND (public.has_permission((select auth.uid()), marketing_campaigns.tenant_id, 'ads.edit')
        OR public.has_permission((select auth.uid()), marketing_campaigns.tenant_id, 'ads.approve')
        OR public.has_permission((select auth.uid()), marketing_campaigns.tenant_id, 'ads.manage'))
  ))
);

DROP POLICY IF EXISTS company_scope_marketing_campaigns_delete ON public.marketing_campaigns;
CREATE POLICY company_scope_marketing_campaigns_delete
ON public.marketing_campaigns AS RESTRICTIVE FOR DELETE TO authenticated
USING (
  public.is_super_owner((select auth.uid()))
  OR EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id=(select auth.uid()) AND ur.tenant_id=marketing_campaigns.tenant_id
      AND ur.role='owner' AND ur.company_id IS NULL
  )
  OR (company_id IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id=(select auth.uid()) AND ur.tenant_id=marketing_campaigns.tenant_id
      AND ur.company_id=marketing_campaigns.company_id AND ur.role IN ('owner','manager')
      AND (public.has_permission((select auth.uid()), marketing_campaigns.tenant_id, 'ads.delete')
        OR public.has_permission((select auth.uid()), marketing_campaigns.tenant_id, 'ads.manage'))
  ))
);

-- Additive permissive policies let granular custom roles perform the exact
-- action while preserving the existing manage/owner policies as compatibility.
DROP POLICY IF EXISTS granular_ads_create ON public.marketing_campaigns;
CREATE POLICY granular_ads_create ON public.marketing_campaigns
FOR INSERT TO authenticated
WITH CHECK (public.has_permission((select auth.uid()), tenant_id, 'ads.create'));

DROP POLICY IF EXISTS granular_ads_edit_approve ON public.marketing_campaigns;
CREATE POLICY granular_ads_edit_approve ON public.marketing_campaigns
FOR UPDATE TO authenticated
USING (
  public.has_permission((select auth.uid()), tenant_id, 'ads.edit')
  OR public.has_permission((select auth.uid()), tenant_id, 'ads.approve')
)
WITH CHECK (
  public.has_permission((select auth.uid()), tenant_id, 'ads.edit')
  OR public.has_permission((select auth.uid()), tenant_id, 'ads.approve')
);

DROP POLICY IF EXISTS granular_ads_delete ON public.marketing_campaigns;
CREATE POLICY granular_ads_delete ON public.marketing_campaigns
FOR DELETE TO authenticated
USING (public.has_permission((select auth.uid()), tenant_id, 'ads.delete'));

-- Keep active scheduled offers available to POS users. Management viewers can
-- additionally read draft/archived offers within their existing scope.
DROP POLICY IF EXISTS permission_gate_promotional_offers_select ON public.promotional_offers;

DROP POLICY IF EXISTS permission_gate_promotional_offers_insert ON public.promotional_offers;
CREATE POLICY permission_gate_promotional_offers_insert
ON public.promotional_offers AS RESTRICTIVE FOR INSERT TO authenticated
WITH CHECK (
  public.has_permission((select auth.uid()), tenant_id, 'promotions.create')
  OR public.has_permission((select auth.uid()), tenant_id, 'promotions.manage')
);

DROP POLICY IF EXISTS permission_gate_promotional_offers_update ON public.promotional_offers;
CREATE POLICY permission_gate_promotional_offers_update
ON public.promotional_offers AS RESTRICTIVE FOR UPDATE TO authenticated
USING (
  public.has_permission((select auth.uid()), tenant_id, 'promotions.edit')
  OR public.has_permission((select auth.uid()), tenant_id, 'promotions.approve')
  OR public.has_permission((select auth.uid()), tenant_id, 'promotions.manage')
)
WITH CHECK (
  public.has_permission((select auth.uid()), tenant_id, 'promotions.edit')
  OR public.has_permission((select auth.uid()), tenant_id, 'promotions.approve')
  OR public.has_permission((select auth.uid()), tenant_id, 'promotions.manage')
);

DROP POLICY IF EXISTS permission_gate_promotional_offers_delete ON public.promotional_offers;
CREATE POLICY permission_gate_promotional_offers_delete
ON public.promotional_offers AS RESTRICTIVE FOR DELETE TO authenticated
USING (
  public.has_permission((select auth.uid()), tenant_id, 'promotions.delete')
  OR public.has_permission((select auth.uid()), tenant_id, 'promotions.manage')
);

DROP POLICY IF EXISTS granular_promotions_view ON public.promotional_offers;
CREATE POLICY granular_promotions_view ON public.promotional_offers
FOR SELECT TO authenticated
USING (
  public.has_permission((select auth.uid()), tenant_id, 'promotions.view')
);

DROP POLICY IF EXISTS granular_promotions_create ON public.promotional_offers;
CREATE POLICY granular_promotions_create ON public.promotional_offers
FOR INSERT TO authenticated
WITH CHECK (public.has_permission((select auth.uid()), tenant_id, 'promotions.create'));

DROP POLICY IF EXISTS granular_promotions_edit_approve ON public.promotional_offers;
CREATE POLICY granular_promotions_edit_approve ON public.promotional_offers
FOR UPDATE TO authenticated
USING (
  public.has_permission((select auth.uid()), tenant_id, 'promotions.edit')
  OR public.has_permission((select auth.uid()), tenant_id, 'promotions.approve')
)
WITH CHECK (
  public.has_permission((select auth.uid()), tenant_id, 'promotions.edit')
  OR public.has_permission((select auth.uid()), tenant_id, 'promotions.approve')
);

DROP POLICY IF EXISTS granular_promotions_delete ON public.promotional_offers;
CREATE POLICY granular_promotions_delete ON public.promotional_offers
FOR DELETE TO authenticated
USING (public.has_permission((select auth.uid()), tenant_id, 'promotions.delete'));

-- Redemptions remain branch/company scoped; view permission unlocks analytics.
DROP POLICY IF EXISTS granular_promotions_read_redemptions ON public.promotion_redemptions;
CREATE POLICY granular_promotions_read_redemptions ON public.promotion_redemptions
FOR SELECT TO authenticated
USING (
  public.has_permission((select auth.uid()), tenant_id, 'promotions.view')
  AND private.is_tenant_member((select auth.uid()), tenant_id)
  AND (
    company_id IS NULL
    OR private.is_company_member(tenant_id, company_id)
    OR private.can_access_branch((select auth.uid()), tenant_id, branch_id)
  )
  AND private.can_access_branch((select auth.uid()), tenant_id, branch_id)
);

-- The action-only permissive policies below must never become a tenant-wide
-- bypass. Add independent restrictive row-scope checks before using them.
DROP POLICY IF EXISTS promotional_offers_granular_scope_select ON public.promotional_offers;
CREATE POLICY promotional_offers_granular_scope_select
ON public.promotional_offers AS RESTRICTIVE FOR SELECT TO authenticated
USING (
  public.is_super_owner((select auth.uid()))
  OR (
    private.is_tenant_member((select auth.uid()), tenant_id)
    AND (
      (company_id IS NULL AND branch_id IS NULL AND EXISTS (
        SELECT 1 FROM public.user_roles ur
        WHERE ur.user_id=(select auth.uid()) AND ur.tenant_id=promotional_offers.tenant_id
          AND ur.company_id IS NULL
      ))
      OR (company_id IS NULL AND branch_id IS NOT NULL
        AND private.can_access_branch((select auth.uid()), tenant_id, branch_id))
      OR (
        company_id IS NOT NULL
        AND (private.is_company_member(tenant_id, company_id)
          OR (branch_id IS NOT NULL AND private.can_access_branch((select auth.uid()), tenant_id, branch_id)))
        AND (branch_id IS NULL OR private.can_access_branch((select auth.uid()), tenant_id, branch_id))
      )
    )
  )
);

DROP POLICY IF EXISTS promotional_offers_granular_scope_insert ON public.promotional_offers;
CREATE POLICY promotional_offers_granular_scope_insert
ON public.promotional_offers AS RESTRICTIVE FOR INSERT TO authenticated
WITH CHECK (
  public.is_super_owner((select auth.uid()))
  OR (
    private.is_tenant_member((select auth.uid()), tenant_id)
    AND (
      (company_id IS NULL AND branch_id IS NULL AND EXISTS (
        SELECT 1 FROM public.user_roles ur
        WHERE ur.user_id=(select auth.uid()) AND ur.tenant_id=promotional_offers.tenant_id
          AND ur.company_id IS NULL
      ))
      OR (company_id IS NULL AND branch_id IS NOT NULL
        AND private.can_access_branch((select auth.uid()), tenant_id, branch_id))
      OR (
        company_id IS NOT NULL
        AND (private.is_company_member(tenant_id, company_id)
          OR (branch_id IS NOT NULL AND private.can_access_branch((select auth.uid()), tenant_id, branch_id)))
        AND (branch_id IS NULL OR private.can_access_branch((select auth.uid()), tenant_id, branch_id))
      )
    )
  )
);

DROP POLICY IF EXISTS promotional_offers_granular_scope_update ON public.promotional_offers;
CREATE POLICY promotional_offers_granular_scope_update
ON public.promotional_offers AS RESTRICTIVE FOR UPDATE TO authenticated
USING (
  public.is_super_owner((select auth.uid()))
  OR (
    private.is_tenant_member((select auth.uid()), tenant_id)
    AND (
      (company_id IS NULL AND branch_id IS NULL AND EXISTS (
        SELECT 1 FROM public.user_roles ur
        WHERE ur.user_id=(select auth.uid()) AND ur.tenant_id=promotional_offers.tenant_id
          AND ur.company_id IS NULL
      ))
      OR (company_id IS NULL AND branch_id IS NOT NULL
        AND private.can_access_branch((select auth.uid()), tenant_id, branch_id))
      OR (
        company_id IS NOT NULL
        AND (private.is_company_member(tenant_id, company_id)
          OR (branch_id IS NOT NULL AND private.can_access_branch((select auth.uid()), tenant_id, branch_id)))
        AND (branch_id IS NULL OR private.can_access_branch((select auth.uid()), tenant_id, branch_id))
      )
    )
  )
)
WITH CHECK (
  public.is_super_owner((select auth.uid()))
  OR (
    private.is_tenant_member((select auth.uid()), tenant_id)
    AND (
      (company_id IS NULL AND branch_id IS NULL AND EXISTS (
        SELECT 1 FROM public.user_roles ur
        WHERE ur.user_id=(select auth.uid()) AND ur.tenant_id=promotional_offers.tenant_id
          AND ur.company_id IS NULL
      ))
      OR (company_id IS NULL AND branch_id IS NOT NULL
        AND private.can_access_branch((select auth.uid()), tenant_id, branch_id))
      OR (
        company_id IS NOT NULL
        AND (private.is_company_member(tenant_id, company_id)
          OR (branch_id IS NOT NULL AND private.can_access_branch((select auth.uid()), tenant_id, branch_id)))
        AND (branch_id IS NULL OR private.can_access_branch((select auth.uid()), tenant_id, branch_id))
      )
    )
  )
);

DROP POLICY IF EXISTS promotional_offers_granular_scope_delete ON public.promotional_offers;
CREATE POLICY promotional_offers_granular_scope_delete
ON public.promotional_offers AS RESTRICTIVE FOR DELETE TO authenticated
USING (
  public.is_super_owner((select auth.uid()))
  OR (
    private.is_tenant_member((select auth.uid()), tenant_id)
    AND (
      (company_id IS NULL AND branch_id IS NULL AND EXISTS (
        SELECT 1 FROM public.user_roles ur
        WHERE ur.user_id=(select auth.uid()) AND ur.tenant_id=promotional_offers.tenant_id
          AND ur.company_id IS NULL
      ))
      OR (company_id IS NULL AND branch_id IS NOT NULL
        AND private.can_access_branch((select auth.uid()), tenant_id, branch_id))
      OR (
        company_id IS NOT NULL
        AND (private.is_company_member(tenant_id, company_id)
          OR (branch_id IS NOT NULL AND private.can_access_branch((select auth.uid()), tenant_id, branch_id)))
        AND (branch_id IS NULL OR private.can_access_branch((select auth.uid()), tenant_id, branch_id))
      )
    )
  )
);

COMMIT;
-- END MIGRATION: 20261125020000_granular_marketing_rls_alignment.sql

-- SOURCE MIGRATION: 20261125030000_section_crud_permissions.sql
-- Expand action-level permissions for operational and enterprise master-data sections.
-- Existing *.manage grants remain compatible and are mirrored into the new keys.
BEGIN;

INSERT INTO public.permissions (key, label_ar, label_en, category)
VALUES
  ('reports.print','طباعة التقارير','Print reports','reports'),
  ('ads.print','طباعة الإعلانات','Print advertising campaigns','marketing'),
  ('ads.export','تصدير الإعلانات','Export advertising campaigns','marketing'),
  ('promotions.print','طباعة العروض','Print promotional offers','marketing'),
  ('promotions.export','تصدير العروض','Export promotional offers','marketing'),
  ('categories.create','إضافة التصنيفات','Create categories','catalog'),
  ('categories.edit','تعديل التصنيفات','Edit categories','catalog'),
  ('categories.delete','حذف التصنيفات','Delete categories','catalog'),
  ('categories.print','طباعة التصنيفات','Print categories','catalog'),
  ('categories.export','تصدير التصنيفات','Export categories','catalog'),
  ('customers.create','إضافة العملاء','Create customers','crm'),
  ('customers.edit','تعديل العملاء','Edit customers','crm'),
  ('customers.delete','إيقاف العملاء','Deactivate customers','crm'),
  ('customers.print','طباعة العملاء','Print customers','crm'),
  ('customers.export','تصدير العملاء','Export customers','crm'),
  ('expenses.create','إضافة المصروفات','Create expenses','finance'),
  ('expenses.edit','تعديل المصروفات','Edit expenses','finance'),
  ('expenses.delete','حذف المصروفات','Delete expenses','finance'),
  ('expenses.print','طباعة المصروفات','Print expenses','finance'),
  ('expenses.export','تصدير المصروفات','Export expenses','finance'),
  ('expense_categories.create','إضافة تصنيفات المصروفات','Create expense categories','finance'),
  ('expense_categories.edit','تعديل تصنيفات المصروفات','Edit expense categories','finance'),
  ('expense_categories.delete','حذف تصنيفات المصروفات','Delete expense categories','finance'),
  ('suppliers.create','إضافة الموردين','Create suppliers','purchasing'),
  ('suppliers.edit','تعديل الموردين','Edit suppliers','purchasing'),
  ('suppliers.delete','إيقاف الموردين','Deactivate suppliers','purchasing'),
  ('suppliers.print','طباعة الموردين','Print suppliers','purchasing'),
  ('suppliers.export','تصدير الموردين','Export suppliers','purchasing'),
  ('departments.create','إضافة الأقسام','Create departments','hr'),
  ('departments.edit','تعديل الأقسام','Edit departments','hr'),
  ('departments.delete','حذف الأقسام','Delete departments','hr'),
  ('departments.print','طباعة الأقسام','Print departments','hr'),
  ('departments.export','تصدير الأقسام','Export departments','hr'),
  ('job_titles.create','إضافة المسميات الوظيفية','Create job titles','hr'),
  ('job_titles.edit','تعديل المسميات الوظيفية','Edit job titles','hr'),
  ('job_titles.delete','حذف المسميات الوظيفية','Delete job titles','hr'),
  ('job_titles.print','طباعة المسميات الوظيفية','Print job titles','hr'),
  ('job_titles.export','تصدير المسميات الوظيفية','Export job titles','hr'),
  ('employment_types.create','إضافة أنواع التوظيف','Create employment types','hr'),
  ('employment_types.edit','تعديل أنواع التوظيف','Edit employment types','hr'),
  ('employment_types.delete','حذف أنواع التوظيف','Delete employment types','hr'),
  ('employment_types.print','طباعة أنواع التوظيف','Print employment types','hr'),
  ('employment_types.export','تصدير أنواع التوظيف','Export employment types','hr'),
  ('companies.create','إضافة الشركات','Create companies','system'),
  ('companies.edit','تعديل الشركات','Edit companies','system'),
  ('companies.delete','حذف الشركات','Delete companies','system'),
  ('companies.print','طباعة الشركات','Print companies','system'),
  ('companies.export','تصدير الشركات','Export companies','system'),
  ('hr.employees.create','إضافة الموظفين','Create employees','hr'),
  ('hr.employees.edit','تعديل الموظفين','Edit employees','hr'),
  ('hr.employees.delete','حذف الموظفين','Delete employees','hr'),
  ('hr.employees.print','طباعة الموظفين','Print employees','hr'),
  ('hr.employees.export','تصدير الموظفين','Export employees','hr'),
  ('hr.attendance.create','تسجيل الحضور','Create attendance records','hr'),
  ('hr.attendance.edit','تعديل الحضور','Edit attendance records','hr'),
  ('hr.attendance.delete','حذف سجلات الحضور','Delete attendance records','hr'),
  ('hr.attendance.export','تصدير الحضور','Export attendance','hr'),
  ('hr.compensation.create','إضافة المستحقات والاستقطاعات','Create compensation records','hr'),
  ('hr.compensation.edit','تعديل المستحقات والاستقطاعات','Edit compensation records','hr'),
  ('hr.compensation.delete','حذف المستحقات والاستقطاعات','Delete compensation records','hr'),
  ('hr.compensation.print','طباعة المستحقات والاستقطاعات','Print compensation','hr'),
  ('hr.compensation.export','تصدير المستحقات والاستقطاعات','Export compensation','hr'),
  ('hr.leaves.create','إنشاء طلبات الإجازة','Create leave requests','hr'),
  ('hr.leaves.edit','تعديل طلبات الإجازة','Edit leave requests','hr'),
  ('hr.leaves.delete','حذف طلبات الإجازة','Delete leave requests','hr'),
  ('hr.leaves.export','تصدير الإجازات','Export leave requests','hr'),
  ('hr.payroll.export','تصدير الرواتب','Export payroll','hr'),
  ('notifications.create','إنشاء الإشعارات','Create notifications','system'),
  ('notifications.edit','تعديل الإشعارات','Edit notifications','system'),
  ('notifications.delete','حذف الإشعارات','Delete notifications','system'),
  ('branches.print','طباعة الفروع','Print branches','branches'),
  ('branches.export','تصدير الفروع','Export branches','branches'),
  ('products.print','طباعة المنتجات','Print products','catalog'),
  ('products.export','تصدير المنتجات','Export products','catalog'),
  ('purchases.returns.create','إنشاء مرتجعات المشتريات','Create purchase returns','purchasing'),
  ('purchases.returns.edit','تعديل مرتجعات المشتريات','Edit purchase returns','purchasing'),
  ('purchases.returns.delete','حذف مرتجعات المشتريات','Delete purchase returns','purchasing'),
  ('purchases.print','طباعة المشتريات','Print purchases','purchasing'),
  ('purchases.export','تصدير المشتريات','Export purchases','purchasing'),
  ('inventory.print','طباعة المخزون','Print inventory','inventory'),
  ('inventory.export','تصدير المخزون','Export inventory','inventory'),
  ('cash.print','طباعة الورديات','Print cash sessions','finance'),
  ('cash.export','تصدير الورديات','Export cash sessions','finance')
ON CONFLICT (key) DO NOTHING;

-- Mirror legacy management grants into CRUD actions for built-in and custom roles.
-- Read-only access never implies permission to print or export sensitive records.
-- Do not derive print/export from view: reading data must not imply permission to
-- print or extract it. Those action keys are granted explicitly to authorized roles.
WITH permission_map(legacy_key, new_key) AS (VALUES
  ('categories.manage','categories.create'),('categories.manage','categories.edit'),('categories.manage','categories.delete'),
  ('customers.manage','customers.create'),('customers.manage','customers.edit'),('customers.manage','customers.delete'),
  ('expenses.manage','expenses.create'),('expenses.manage','expenses.edit'),('expenses.manage','expenses.delete'),
  ('expense_categories.manage','expense_categories.create'),('expense_categories.manage','expense_categories.edit'),('expense_categories.manage','expense_categories.delete'),
  ('suppliers.manage','suppliers.create'),('suppliers.manage','suppliers.edit'),('suppliers.manage','suppliers.delete'),
  ('departments.manage','departments.create'),('departments.manage','departments.edit'),('departments.manage','departments.delete'),
  ('job_titles.manage','job_titles.create'),('job_titles.manage','job_titles.edit'),('job_titles.manage','job_titles.delete'),
  ('employment_types.manage','employment_types.create'),('employment_types.manage','employment_types.edit'),('employment_types.manage','employment_types.delete'),
  ('companies.manage','companies.create'),('companies.manage','companies.edit'),('companies.manage','companies.delete'),
  ('hr.employees.manage','hr.employees.create'),('hr.employees.manage','hr.employees.edit'),('hr.employees.manage','hr.employees.delete'),
  ('hr.attendance.manage','hr.attendance.create'),('hr.attendance.manage','hr.attendance.edit'),('hr.attendance.manage','hr.attendance.delete'),
  ('hr.compensation.manage','hr.compensation.create'),('hr.compensation.manage','hr.compensation.edit'),('hr.compensation.manage','hr.compensation.delete'),
  ('hr.manage','hr.leaves.create'),('hr.manage','hr.leaves.edit'),('hr.manage','hr.leaves.delete'),
  ('notifications.manage','notifications.create'),('notifications.manage','notifications.edit'),('notifications.manage','notifications.delete'),
  ('cash.open_close','cash.open'),('cash.open_close','cash.close')
)
INSERT INTO public.role_permissions (tenant_id, role_kind, builtin_role, custom_role_id, permission_key)
SELECT rp.tenant_id, rp.role_kind, rp.builtin_role, rp.custom_role_id, pm.new_key
FROM public.role_permissions rp
JOIN permission_map pm ON pm.legacy_key=rp.permission_key
WHERE rp.role_kind='builtin'
   OR (rp.role_kind='custom' AND rp.tenant_id IS NOT NULL AND rp.custom_role_id IS NOT NULL)
ON CONFLICT DO NOTHING;

-- Replace the action gates for these tables. Existing tenant/company/branch
-- scope policies remain in force; legacy manage keys remain valid fallbacks.
DO $section_crud_gates$
DECLARE
  r record;
  v_table text;
  v_insert text;
  v_update text;
  v_delete text;
  v_legacy text;
BEGIN
  FOR r IN SELECT * FROM (VALUES
    ('categories','categories.create','categories.edit','categories.delete','categories.manage'),
    ('customers','customers.create','customers.edit','customers.delete','customers.manage'),
    ('expenses','expenses.create','expenses.edit','expenses.delete','expenses.manage'),
    ('expense_categories','expense_categories.create','expense_categories.edit','expense_categories.delete','expense_categories.manage'),
    ('suppliers','suppliers.create','suppliers.edit','suppliers.delete','suppliers.manage'),
    ('departments','departments.create','departments.edit','departments.delete','departments.manage'),
    ('job_titles','job_titles.create','job_titles.edit','job_titles.delete','job_titles.manage'),
    ('employment_types','employment_types.create','employment_types.edit','employment_types.delete','employment_types.manage'),
    ('companies','companies.create','companies.edit','companies.delete','companies.manage'),
    ('employees','hr.employees.create','hr.employees.edit','hr.employees.delete','hr.employees.manage'),
    ('attendance','hr.attendance.create','hr.attendance.edit','hr.attendance.delete','hr.attendance.manage'),
    ('bonuses','hr.compensation.create','hr.compensation.edit','hr.compensation.delete','hr.compensation.manage'),
    ('deductions','hr.compensation.create','hr.compensation.edit','hr.compensation.delete','hr.compensation.manage'),
    ('leave_types','hr.leaves.create','hr.leaves.edit','hr.leaves.delete','hr.manage'),
    ('notifications','notifications.create','notifications.edit','notifications.delete','notifications.manage'),
    ('purchase_returns','purchases.returns.create','purchases.returns.edit','purchases.returns.delete','purchases.manage'),
    ('purchase_return_items','purchases.returns.create','purchases.returns.edit','purchases.returns.delete','purchases.manage')
  ) AS m(table_name, insert_key, update_key, delete_key, legacy_key)
  LOOP
    v_table := r.table_name;
    IF to_regclass(format('public.%I', v_table)) IS NULL THEN CONTINUE; END IF;
    IF NOT EXISTS (SELECT 1 FROM information_schema.columns
      WHERE table_schema='public' AND table_name=v_table AND column_name='tenant_id') THEN CONTINUE; END IF;

    EXECUTE format('DROP POLICY IF EXISTS permission_gate_%I_insert ON public.%I',v_table,v_table);
    EXECUTE format('CREATE POLICY permission_gate_%I_insert ON public.%I AS RESTRICTIVE FOR INSERT TO authenticated WITH CHECK (public.has_permission((select auth.uid()), tenant_id, %L) OR public.has_permission((select auth.uid()), tenant_id, %L))',v_table,v_table,r.insert_key,r.legacy_key);

    EXECUTE format('DROP POLICY IF EXISTS permission_gate_%I_update ON public.%I',v_table,v_table);
    EXECUTE format('CREATE POLICY permission_gate_%I_update ON public.%I AS RESTRICTIVE FOR UPDATE TO authenticated USING (public.has_permission((select auth.uid()), tenant_id, %L) OR public.has_permission((select auth.uid()), tenant_id, %L)) WITH CHECK (public.has_permission((select auth.uid()), tenant_id, %L) OR public.has_permission((select auth.uid()), tenant_id, %L))',v_table,v_table,r.update_key,r.legacy_key,r.update_key,r.legacy_key);

    EXECUTE format('DROP POLICY IF EXISTS permission_gate_%I_delete ON public.%I',v_table,v_table);
    EXECUTE format('CREATE POLICY permission_gate_%I_delete ON public.%I AS RESTRICTIVE FOR DELETE TO authenticated USING (public.has_permission((select auth.uid()), tenant_id, %L) OR public.has_permission((select auth.uid()), tenant_id, %L))',v_table,v_table,r.delete_key,r.legacy_key);
  END LOOP;
END
$section_crud_gates$;

-- Leave requests retain employee self-service INSERT and approval UPDATE rules.
-- Only administrative deletion is action-gated and branch-scoped here.
DROP POLICY IF EXISTS permission_gate_leave_requests_delete_action ON public.leave_requests;
CREATE POLICY permission_gate_leave_requests_delete_action
ON public.leave_requests AS RESTRICTIVE FOR DELETE TO authenticated
USING (
  (
    public.has_permission((select auth.uid()), tenant_id, 'hr.leaves.delete')
    OR public.has_permission((select auth.uid()), tenant_id, 'hr.manage')
  )
  AND EXISTS (
    SELECT 1 FROM public.employees e
    WHERE e.id=leave_requests.employee_id
      AND e.tenant_id=leave_requests.tenant_id
      AND (e.branch_id IS NULL OR private.can_access_branch((select auth.uid()), e.tenant_id, e.branch_id))
  )
);

COMMIT;
-- END MIGRATION: 20261125030000_section_crud_permissions.sql

-- SOURCE MIGRATION: 20261125060000_audit_history_permission_reads.sql
-- Allow explicitly authorized custom roles to read audit and login history.
-- Existing restrictive company/branch boundaries and action gates remain active.
BEGIN;

DROP POLICY IF EXISTS audit_logs_permission_read ON public.audit_logs;
CREATE POLICY audit_logs_permission_read
ON public.audit_logs
FOR SELECT TO authenticated
USING (
  public.has_permission((select auth.uid()), tenant_id, 'audit.view')
);

DROP POLICY IF EXISTS login_history_permission_read ON public.login_history;
CREATE POLICY login_history_permission_read
ON public.login_history
FOR SELECT TO authenticated
USING (
  tenant_id IS NOT NULL
  AND public.has_permission((select auth.uid()), tenant_id, 'login_history.view')
);

COMMIT;
-- END MIGRATION: 20261125060000_audit_history_permission_reads.sql

-- SOURCE MIGRATION: 20261125070000_private_purchase_rpc_wrappers.sql
-- =====================================================================
-- Preserve the already-private privileged implementations created by the
-- baseline hardening migration. Replace their bodies with the latest permission-
-- checked implementations rather than ALTER ... SET SCHEMA (which collides when
-- the private overload already exists).
BEGIN;

GRANT USAGE ON SCHEMA private TO authenticated, service_role;

CREATE OR REPLACE FUNCTION private.create_purchase_with_items(
  _tenant_id uuid,
  _branch_id uuid,
  _user_id uuid,
  _supplier_id uuid,
  _reference text,
  _notes text,
  _items jsonb
)
RETURNS public.purchases
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $$
DECLARE
  v_item jsonb;
  v_product_id uuid;
  v_quantity numeric(14,3);
  v_cost_price numeric(12,2);
  v_line_total numeric(12,2);
  v_total numeric(12,2) := 0;
  v_purchase public.purchases%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL OR auth.uid() <> _user_id THEN
    RAISE EXCEPTION 'Authenticated purchaser identity mismatch'
      USING ERRCODE = '42501';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM public.branches
    WHERE id = _branch_id
      AND tenant_id = _tenant_id
      AND is_active = true
  ) THEN
    RAISE EXCEPTION 'Purchase branch does not belong to the requested tenant or is inactive'
      USING ERRCODE = '23503';
  END IF;

  IF NOT (
    (
      public.has_permission(auth.uid(), _tenant_id, 'purchases.create')
      OR public.has_permission(auth.uid(), _tenant_id, 'purchases.manage')
    )
    AND private.can_access_branch(auth.uid(), _tenant_id, _branch_id)
  )
  THEN
    RAISE EXCEPTION 'You cannot receive purchases in this branch'
      USING ERRCODE = '42501';
  END IF;

  IF _supplier_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.suppliers
     WHERE id = _supplier_id AND tenant_id = _tenant_id AND is_active = true
  ) THEN
    RAISE EXCEPTION 'Supplier does not belong to the requested tenant or is inactive'
      USING ERRCODE = '23503';
  END IF;

  IF _items IS NULL OR jsonb_typeof(_items) IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'Purchase items must be a JSON array'
      USING ERRCODE = '22023';
  END IF;
  IF jsonb_array_length(_items) = 0 OR jsonb_array_length(_items) > 300 THEN
    RAISE EXCEPTION 'Purchase must contain between 1 and 300 items'
      USING ERRCODE = '22023';
  END IF;

  -- Validate all products and calculate the total server-side.
  FOR v_item IN
    SELECT value FROM jsonb_array_elements(_items)
     ORDER BY (value->>'product_id')::uuid
  LOOP
    v_product_id := (v_item->>'product_id')::uuid;
    v_quantity := (v_item->>'quantity')::numeric;
    v_cost_price := (v_item->>'cost_price')::numeric;

    IF v_quantity IS NULL OR v_quantity <= 0 OR v_quantity > 999999.999
       OR v_cost_price IS NULL OR v_cost_price = 'NaN'::numeric OR v_cost_price < 0
    THEN
      RAISE EXCEPTION 'Invalid purchase quantity or cost price'
        USING ERRCODE = '22023';
    END IF;

    PERFORM 1
      FROM public.products
     WHERE id = v_product_id
       AND tenant_id = _tenant_id
       AND is_active = true
     FOR UPDATE;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Purchase product is unavailable or belongs to another tenant'
        USING ERRCODE = '23503';
    END IF;

    v_line_total := round(v_quantity * v_cost_price, 2);
    v_total := v_total + v_line_total;
  END LOOP;

  INSERT INTO public.purchases (
    tenant_id, branch_id, supplier_id, user_id,
    reference, notes, total, status
  )
  VALUES (
    _tenant_id, _branch_id, _supplier_id, _user_id,
    NULLIF(btrim(_reference), ''), NULLIF(btrim(_notes), ''),
    round(v_total, 2), 'received'
  )
  RETURNING * INTO v_purchase;

  -- Existing purchase-item trigger updates inventory and records the stock
  -- transaction in this same database transaction.
  FOR v_item IN
    SELECT value FROM jsonb_array_elements(_items)
     ORDER BY (value->>'product_id')::uuid
  LOOP
    v_product_id := (v_item->>'product_id')::uuid;
    v_quantity := (v_item->>'quantity')::numeric;
    v_cost_price := (v_item->>'cost_price')::numeric;

    INSERT INTO public.purchase_items (
      tenant_id, purchase_id, product_id, quantity, cost_price, line_total
    )
    VALUES (
      _tenant_id, v_purchase.id, v_product_id, v_quantity, v_cost_price,
      round(v_quantity * v_cost_price, 2)
    );
  END LOOP;

  RETURN v_purchase;
END;
$$;

ALTER FUNCTION private.create_purchase_with_items(uuid, uuid, uuid, uuid, text, text, jsonb)
  SET search_path = pg_catalog, public, private, pg_temp;
REVOKE ALL ON FUNCTION private.create_purchase_with_items(uuid, uuid, uuid, uuid, text, text, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.create_purchase_with_items(uuid, uuid, uuid, uuid, text, text, jsonb) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.create_purchase_with_items(
  _tenant_id uuid, _branch_id uuid, _user_id uuid, _supplier_id uuid,
  _reference text, _notes text, _items jsonb
)
RETURNS public.purchases
LANGUAGE sql
SECURITY INVOKER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
  SELECT private.create_purchase_with_items(
    _tenant_id, _branch_id, _user_id, _supplier_id, _reference, _notes, _items
  );
$function$;
REVOKE ALL ON FUNCTION public.create_purchase_with_items(uuid, uuid, uuid, uuid, text, text, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_purchase_with_items(uuid, uuid, uuid, uuid, text, text, jsonb) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION private.create_purchase_return(
  _tenant_id uuid,
  _purchase_id uuid,
  _reason text,
  _items jsonb
)
RETURNS public.purchase_returns
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $$
DECLARE
  v_purchase public.purchases%ROWTYPE;
  v_line public.purchase_items%ROWTYPE;
  v_item jsonb;
  v_return public.purchase_returns%ROWTYPE;
  v_item_id uuid;
  v_qty numeric(14,3);
  v_prior_qty numeric(14,3);
  v_total numeric(12,2) := 0;
  v_line_total numeric(12,2);
  v_last_product_id uuid;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501'; END IF;
  IF _tenant_id IS NULL OR _purchase_id IS NULL OR _reason IS NULL OR length(btrim(_reason)) NOT BETWEEN 2 AND 500 THEN
    RAISE EXCEPTION 'Invalid supplier return details' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO v_purchase FROM public.purchases WHERE id = _purchase_id AND tenant_id = _tenant_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Purchase not found in this tenant' USING ERRCODE = 'P0002'; END IF;
  IF v_purchase.status <> 'received' THEN RAISE EXCEPTION 'Only received purchases can be returned' USING ERRCODE = '55000'; END IF;
  IF NOT (
    (
      public.has_permission(auth.uid(), _tenant_id, 'purchases.returns.create')
      OR public.has_permission(auth.uid(), _tenant_id, 'purchases.manage')
    )
    AND private.can_access_branch(auth.uid(), _tenant_id, v_purchase.branch_id)
  ) THEN RAISE EXCEPTION 'You cannot return purchases from this branch' USING ERRCODE = '42501'; END IF;
  IF _items IS NULL OR jsonb_typeof(_items) <> 'array' OR jsonb_array_length(_items) = 0 OR jsonb_array_length(_items) > 300 THEN
    RAISE EXCEPTION 'Return must contain between 1 and 300 items' USING ERRCODE = '22023';
  END IF;
  IF (SELECT count(*) FROM jsonb_array_elements(_items))
     <> (SELECT count(DISTINCT value->>'purchase_item_id') FROM jsonb_array_elements(_items)) THEN
    RAISE EXCEPTION 'A purchase item may appear only once in a return request' USING ERRCODE = '22023';
  END IF;

  FOR v_item IN SELECT value FROM jsonb_array_elements(_items) ORDER BY (value->>'purchase_item_id')::uuid LOOP
    v_item_id := (v_item->>'purchase_item_id')::uuid;
    v_qty := (v_item->>'quantity')::numeric;
    IF v_item_id IS NULL OR v_qty IS NULL OR v_qty <= 0 OR v_qty > 999999.999 THEN
      RAISE EXCEPTION 'Invalid purchase return item or quantity' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO v_line FROM public.purchase_items
    WHERE id = v_item_id AND purchase_id = _purchase_id AND tenant_id = _tenant_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Return item does not belong to this purchase' USING ERRCODE = '23503'; END IF;
    SELECT COALESCE(sum(ri.quantity),0) INTO v_prior_qty
    FROM public.purchase_return_items ri
    JOIN public.purchase_returns r ON r.id = ri.purchase_return_id
    WHERE ri.purchase_item_id = v_item_id AND r.purchase_id = _purchase_id;
    IF v_prior_qty + v_qty > v_line.quantity THEN
      RAISE EXCEPTION 'Return quantity exceeds the remaining purchased quantity for %', v_line.id USING ERRCODE = '23514';
    END IF;
    v_total := v_total + round(v_line.cost_price * v_qty, 2);
  END LOOP;

  INSERT INTO public.purchase_returns (tenant_id, purchase_id, branch_id, processed_by, total, reason)
  VALUES (_tenant_id, _purchase_id, v_purchase.branch_id, auth.uid(), round(v_total,2), btrim(_reason))
  RETURNING * INTO v_return;

  FOR v_item IN SELECT value FROM jsonb_array_elements(_items) ORDER BY (value->>'purchase_item_id')::uuid LOOP
    v_item_id := (v_item->>'purchase_item_id')::uuid;
    v_qty := (v_item->>'quantity')::numeric;
    SELECT * INTO v_line FROM public.purchase_items WHERE id = v_item_id AND purchase_id = _purchase_id AND tenant_id = _tenant_id;
    v_line_total := round(v_line.cost_price * v_qty, 2);

    INSERT INTO public.purchase_return_items (
      tenant_id, purchase_return_id, purchase_item_id, product_id,
      product_name, quantity, cost_price, line_total
    ) VALUES (
      _tenant_id, v_return.id, v_line.id, v_line.product_id,
      COALESCE((SELECT p.name FROM public.products p WHERE p.id=v_line.product_id), 'منتج محذوف'),
      v_qty, v_line.cost_price, v_line_total
    );

    PERFORM public.apply_stock_change(_tenant_id, v_line.product_id, v_purchase.branch_id, -v_qty);
    INSERT INTO public.inventory_transactions (
      tenant_id, product_id, branch_id, user_id, txn_type, quantity,
      reference_type, reference_id, reason
    ) VALUES (
      _tenant_id, v_line.product_id, v_purchase.branch_id, auth.uid(), 'out', -v_qty,
      'purchase_return', v_return.id, 'إرجاع بضاعة إلى المورد'
    );
  END LOOP;
  RETURN v_return;
END;
$$;

ALTER FUNCTION private.create_purchase_return(uuid, uuid, text, jsonb)
  SET search_path = pg_catalog, public, private, pg_temp;
REVOKE ALL ON FUNCTION private.create_purchase_return(uuid, uuid, text, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.create_purchase_return(uuid, uuid, text, jsonb) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.create_purchase_return(
  _tenant_id uuid, _purchase_id uuid, _reason text, _items jsonb
)
RETURNS public.purchase_returns
LANGUAGE sql
SECURITY INVOKER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
  SELECT private.create_purchase_return(_tenant_id, _purchase_id, _reason, _items);
$function$;
REVOKE ALL ON FUNCTION public.create_purchase_return(uuid, uuid, text, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_purchase_return(uuid, uuid, text, jsonb) TO authenticated, service_role;

COMMIT;
-- END MIGRATION: 20261125070000_private_purchase_rpc_wrappers.sql


-- SOURCE MIGRATION: 20261125090000_sensitive_action_audit_triggers.sql
-- Extend the existing audit trail to permission-default, refund/return,
-- inventory, payment, HR and marketing mutations. Existing triggers are kept.
BEGIN;

DO $audit$
DECLARE
  v_table text;
  v_relation regclass;
BEGIN
  FOREACH v_table IN ARRAY ARRAY[
    'attendance',
    'payroll_items',
    'cash_sessions',
    'payments',
    'inventory_transactions',
    'purchase_items',
    'sale_items',
    'sale_refunds',
    'sale_refund_items',
    'purchase_returns',
    'purchase_return_items',
    'marketing_campaigns',
    'promotional_offers'
  ]
  LOOP
    v_relation := to_regclass(format('public.%I', v_table));
    IF v_relation IS NULL THEN
      CONTINUE;
    END IF;

    IF NOT EXISTS (
      SELECT 1
      FROM pg_trigger
      WHERE tgrelid = v_relation
        AND tgfoid = to_regprocedure('public.log_audit_change()')
        AND NOT tgisinternal
    ) THEN
      EXECUTE format(
        'CREATE TRIGGER %I AFTER INSERT OR UPDATE OR DELETE ON public.%I
         FOR EACH ROW EXECUTE FUNCTION public.log_audit_change()',
        'trg_audit_' || v_table,
        v_table
      );
    END IF;
  END LOOP;
END;
$audit$;

-- Keep the generic audit trigger safe for trigger-only execution and a pinned search path.
ALTER FUNCTION public.log_audit_change() SET search_path = pg_catalog, public;
REVOKE EXECUTE ON FUNCTION public.log_audit_change() FROM PUBLIC, anon, authenticated;

-- Global built-in role defaults have tenant_id NULL and are platform-level.
-- Audit only tenant-specific custom-role permission changes here.
DROP TRIGGER IF EXISTS trg_audit_role_permissions_insert_update ON public.role_permissions;
CREATE TRIGGER trg_audit_role_permissions_insert_update
AFTER INSERT OR UPDATE ON public.role_permissions
FOR EACH ROW
WHEN (NEW.tenant_id IS NOT NULL)
EXECUTE FUNCTION public.log_audit_change();

DROP TRIGGER IF EXISTS trg_audit_role_permissions_delete ON public.role_permissions;
CREATE TRIGGER trg_audit_role_permissions_delete
AFTER DELETE ON public.role_permissions
FOR EACH ROW
WHEN (OLD.tenant_id IS NOT NULL)
EXECUTE FUNCTION public.log_audit_change();

COMMIT;
-- END MIGRATION: 20261125090000_sensitive_action_audit_triggers.sql


-- SOURCE MIGRATION: 20261125110000_prevent_product_history_deletion.sql
-- Products are archived, not physically deleted: inventory history must survive.
BEGIN;

DROP POLICY IF EXISTS "Tenant admins manage products" ON public.products;
DROP POLICY IF EXISTS "Tenant members view products" ON public.products;
DROP POLICY IF EXISTS permission_scope_products_delete ON public.products;

CREATE POLICY products_select_permission
ON public.products AS PERMISSIVE
FOR SELECT TO authenticated
USING (
  public.is_super_owner((SELECT auth.uid()))
  OR private.is_tenant_member((SELECT auth.uid()), tenant_id)
);

CREATE POLICY products_create_permission
ON public.products AS PERMISSIVE
FOR INSERT TO authenticated
WITH CHECK (
  public.is_super_owner((SELECT auth.uid()))
  OR (
    private.is_tenant_member((SELECT auth.uid()), tenant_id)
    AND (
      public.has_permission((SELECT auth.uid()), tenant_id, 'products.create')
      OR public.has_permission((SELECT auth.uid()), tenant_id, 'products.manage')
    )
  )
);

CREATE POLICY products_update_permission
ON public.products AS PERMISSIVE
FOR UPDATE TO authenticated
USING (
  public.is_super_owner((SELECT auth.uid()))
  OR (
    private.is_tenant_member((SELECT auth.uid()), tenant_id)
    AND (
      public.has_permission((SELECT auth.uid()), tenant_id, 'products.edit')
      OR public.has_permission((SELECT auth.uid()), tenant_id, 'products.manage')
    )
  )
)
WITH CHECK (
  public.is_super_owner((SELECT auth.uid()))
  OR (
    private.is_tenant_member((SELECT auth.uid()), tenant_id)
    AND (
      public.has_permission((SELECT auth.uid()), tenant_id, 'products.edit')
      OR public.has_permission((SELECT auth.uid()), tenant_id, 'products.manage')
    )
  )
);

REVOKE DELETE ON TABLE public.products FROM PUBLIC, anon, authenticated;

ALTER TABLE public.inventory
  DROP CONSTRAINT IF EXISTS inventory_product_id_fkey;
ALTER TABLE public.inventory
  ADD CONSTRAINT inventory_product_id_fkey
  FOREIGN KEY (product_id) REFERENCES public.products(id) ON DELETE RESTRICT NOT VALID;
ALTER TABLE public.inventory
  VALIDATE CONSTRAINT inventory_product_id_fkey;

ALTER TABLE public.inventory_transactions
  DROP CONSTRAINT IF EXISTS inventory_transactions_product_id_fkey;
ALTER TABLE public.inventory_transactions
  ADD CONSTRAINT inventory_transactions_product_id_fkey
  FOREIGN KEY (product_id) REFERENCES public.products(id) ON DELETE RESTRICT NOT VALID;
ALTER TABLE public.inventory_transactions
  VALIDATE CONSTRAINT inventory_transactions_product_id_fkey;

COMMIT;
-- END MIGRATION: 20261125110000_prevent_product_history_deletion.sql

-- SOURCE MIGRATION: 20261126190000_marketing_ad_spaces_and_branch_targeting.sql
-- Add branch-level targeting and a first-class catalog of advertising spaces.
-- Existing campaign data and placement keys remain backward compatible.
BEGIN;

CREATE TABLE IF NOT EXISTS public.marketing_ad_spaces (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id uuid NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  company_id uuid REFERENCES public.companies(id) ON DELETE RESTRICT,
  branch_id uuid REFERENCES public.branches(id) ON DELETE RESTRICT,
  space_key text NOT NULL CHECK (space_key ~ '^[a-z][a-z0-9_]{1,63}$'),
  name text NOT NULL CHECK (char_length(btrim(name)) BETWEEN 2 AND 120),
  description text NOT NULL DEFAULT '' CHECK (char_length(description) <= 500),
  format text NOT NULL DEFAULT 'banner' CHECK (format IN ('banner','card','inline','pos')),
  is_active boolean NOT NULL DEFAULT true,
  sort_order integer NOT NULL DEFAULT 0 CHECK (sort_order BETWEEN 0 AND 10000),
  created_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT marketing_ad_spaces_id_tenant_unique UNIQUE (id, tenant_id),
  CONSTRAINT marketing_ad_spaces_scope_key_unique
    UNIQUE NULLS NOT DISTINCT (tenant_id, company_id, branch_id, space_key)
);

CREATE INDEX IF NOT EXISTS marketing_ad_spaces_scope_active_idx
  ON public.marketing_ad_spaces (tenant_id, company_id, branch_id, is_active, sort_order);

ALTER TABLE public.marketing_campaigns
  ADD COLUMN IF NOT EXISTS branch_id uuid,
  ADD COLUMN IF NOT EXISTS advertising_space_id uuid;

ALTER TABLE public.marketing_campaigns
  ADD CONSTRAINT marketing_campaigns_branch_id_fkey
  FOREIGN KEY (branch_id) REFERENCES public.branches(id) ON DELETE RESTRICT;

ALTER TABLE public.marketing_campaigns
  ADD CONSTRAINT marketing_campaigns_advertising_space_tenant_fkey
  FOREIGN KEY (advertising_space_id, tenant_id)
  REFERENCES public.marketing_ad_spaces(id, tenant_id) ON DELETE RESTRICT;

CREATE INDEX IF NOT EXISTS marketing_campaigns_tenant_company_branch_status_idx
  ON public.marketing_campaigns (tenant_id, company_id, branch_id, status, sort_order, created_at DESC);
CREATE INDEX IF NOT EXISTS marketing_campaigns_branch_id_idx
  ON public.marketing_campaigns (branch_id) WHERE branch_id IS NOT NULL;

CREATE OR REPLACE FUNCTION private.validate_marketing_ad_space_scope()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
DECLARE
  v_branch_tenant uuid;
  v_branch_company uuid;
BEGIN
  IF NEW.company_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.companies c
    WHERE c.id = NEW.company_id AND c.tenant_id = NEW.tenant_id
  ) THEN
    RAISE EXCEPTION 'Advertising space company must belong to the same tenant'
      USING ERRCODE = '23514';
  END IF;

  IF NEW.branch_id IS NOT NULL THEN
    SELECT b.tenant_id, b.company_id
      INTO v_branch_tenant, v_branch_company
    FROM public.branches b
    WHERE b.id = NEW.branch_id;

    IF NOT FOUND OR v_branch_tenant IS DISTINCT FROM NEW.tenant_id THEN
      RAISE EXCEPTION 'Advertising space branch must belong to the same tenant'
        USING ERRCODE = '23514';
    END IF;

    IF NEW.company_id IS NULL THEN
      NEW.company_id := v_branch_company;
    ELSIF NEW.company_id IS DISTINCT FROM v_branch_company THEN
      RAISE EXCEPTION 'Advertising space branch must belong to its selected company'
        USING ERRCODE = '23514';
    END IF;
  END IF;

  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION private.validate_marketing_ad_space_scope() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.validate_marketing_ad_space_scope() TO service_role;
DROP TRIGGER IF EXISTS marketing_ad_spaces_validate_scope ON public.marketing_ad_spaces;
CREATE TRIGGER marketing_ad_spaces_validate_scope
BEFORE INSERT OR UPDATE OF tenant_id, company_id, branch_id
ON public.marketing_ad_spaces
FOR EACH ROW EXECUTE FUNCTION private.validate_marketing_ad_space_scope();

CREATE OR REPLACE FUNCTION private.validate_marketing_campaign_branch_space()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
DECLARE
  v_branch_tenant uuid;
  v_branch_company uuid;
  v_space_tenant uuid;
  v_space_company uuid;
  v_space_branch uuid;
BEGIN
  IF NEW.branch_id IS NOT NULL THEN
    SELECT b.tenant_id, b.company_id
      INTO v_branch_tenant, v_branch_company
    FROM public.branches b
    WHERE b.id = NEW.branch_id;

    IF NOT FOUND OR v_branch_tenant IS DISTINCT FROM NEW.tenant_id THEN
      RAISE EXCEPTION 'Campaign branch must belong to the same tenant'
        USING ERRCODE = '23514';
    END IF;

    IF NEW.company_id IS NULL THEN
      NEW.company_id := v_branch_company;
    ELSIF NEW.company_id IS DISTINCT FROM v_branch_company THEN
      RAISE EXCEPTION 'Campaign branch must belong to its selected company'
        USING ERRCODE = '23514';
    END IF;
  END IF;

  IF NEW.advertising_space_id IS NOT NULL THEN
    SELECT s.tenant_id, s.company_id, s.branch_id
      INTO v_space_tenant, v_space_company, v_space_branch
    FROM public.marketing_ad_spaces s
    WHERE s.id = NEW.advertising_space_id;

    IF NOT FOUND OR v_space_tenant IS DISTINCT FROM NEW.tenant_id THEN
      RAISE EXCEPTION 'Campaign advertising space must belong to the same tenant'
        USING ERRCODE = '23514';
    END IF;

    IF v_space_company IS DISTINCT FROM NEW.company_id THEN
      RAISE EXCEPTION 'Campaign and advertising space company scopes must match'
        USING ERRCODE = '23514';
    END IF;

    IF v_space_branch IS NOT NULL AND v_space_branch IS DISTINCT FROM NEW.branch_id THEN
      RAISE EXCEPTION 'Campaign and advertising space branch scopes must match'
        USING ERRCODE = '23514';
    END IF;
  END IF;

  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION private.validate_marketing_campaign_branch_space() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.validate_marketing_campaign_branch_space() TO service_role;
DROP TRIGGER IF EXISTS marketing_campaigns_validate_branch_space ON public.marketing_campaigns;
CREATE TRIGGER marketing_campaigns_validate_branch_space
BEFORE INSERT OR UPDATE OF tenant_id, company_id, branch_id, advertising_space_id
ON public.marketing_campaigns
FOR EACH ROW EXECUTE FUNCTION private.validate_marketing_campaign_branch_space();

-- Preserve the existing placement values by materializing one legacy space per
-- tenant/company/placement. No campaign is deleted or rewritten otherwise.
INSERT INTO public.marketing_ad_spaces
  (tenant_id, company_id, space_key, name, description, format, is_active)
SELECT DISTINCT
  mc.tenant_id,
  mc.company_id,
  mc.placement,
  CASE mc.placement
    WHEN 'dashboard_banner' THEN 'الشريط الرئيسي في لوحة التحكم'
    WHEN 'dashboard_card' THEN 'بطاقة إعلانية في لوحة التحكم'
    WHEN 'pos_promo' THEN 'المساحة الترويجية في نقطة البيع'
    ELSE mc.placement
  END,
  'مساحة ترحّلت تلقائياً للحفاظ على الحملات الحالية.',
  CASE mc.placement
    WHEN 'dashboard_banner' THEN 'banner'
    WHEN 'dashboard_card' THEN 'card'
    WHEN 'pos_promo' THEN 'pos'
    ELSE 'inline'
  END,
  true
FROM public.marketing_campaigns mc
ON CONFLICT ON CONSTRAINT marketing_ad_spaces_scope_key_unique DO NOTHING;

UPDATE public.marketing_campaigns mc
SET advertising_space_id = s.id
FROM public.marketing_ad_spaces s
WHERE mc.advertising_space_id IS NULL
  AND s.tenant_id = mc.tenant_id
  AND s.company_id IS NOT DISTINCT FROM mc.company_id
  AND s.branch_id IS NULL
  AND s.space_key = mc.placement;

ALTER TABLE public.marketing_ad_spaces ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.marketing_ad_spaces FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.marketing_ad_spaces TO authenticated;
GRANT ALL ON public.marketing_ad_spaces TO service_role;

DROP POLICY IF EXISTS marketing_ad_spaces_tenant_read ON public.marketing_ad_spaces;
CREATE POLICY marketing_ad_spaces_tenant_read
ON public.marketing_ad_spaces
AS PERMISSIVE FOR SELECT TO authenticated
USING (
  private.is_tenant_member((SELECT auth.uid()), tenant_id)
  OR public.is_super_owner((SELECT auth.uid()))
);

DROP POLICY IF EXISTS marketing_ad_spaces_tenant_admin_gate ON public.marketing_ad_spaces;
CREATE POLICY marketing_ad_spaces_tenant_admin_gate
ON public.marketing_ad_spaces
AS PERMISSIVE FOR ALL TO authenticated
USING (
  private.is_tenant_admin((SELECT auth.uid()), tenant_id)
  OR public.is_super_owner((SELECT auth.uid()))
)
WITH CHECK (
  private.is_tenant_admin((SELECT auth.uid()), tenant_id)
  OR public.is_super_owner((SELECT auth.uid()))
);

DROP POLICY IF EXISTS marketing_ad_spaces_scope_select ON public.marketing_ad_spaces;
CREATE POLICY marketing_ad_spaces_scope_select
ON public.marketing_ad_spaces
AS RESTRICTIVE FOR SELECT TO authenticated
USING (
  public.is_super_owner((SELECT auth.uid()))
  OR EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id = (SELECT auth.uid()) AND ur.tenant_id = marketing_ad_spaces.tenant_id
      AND ur.role = 'owner' AND ur.company_id IS NULL
  )
  OR (
    company_id IS NULL
    AND private.is_tenant_member((SELECT auth.uid()), tenant_id)
  )
  OR (
    company_id IS NOT NULL
    AND private.is_company_member(tenant_id, company_id)
    AND (branch_id IS NULL OR private.can_access_branch((SELECT auth.uid()), tenant_id, branch_id))
  )
);

DROP POLICY IF EXISTS marketing_ad_spaces_scope_insert ON public.marketing_ad_spaces;
CREATE POLICY marketing_ad_spaces_scope_insert
ON public.marketing_ad_spaces
AS RESTRICTIVE FOR INSERT TO authenticated
WITH CHECK (
  public.is_super_owner((SELECT auth.uid()))
  OR EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id = (SELECT auth.uid()) AND ur.tenant_id = marketing_ad_spaces.tenant_id
      AND ur.role = 'owner' AND ur.company_id IS NULL
  )
  OR (
    company_id IS NOT NULL
    AND EXISTS (
      SELECT 1 FROM public.user_roles ur
      WHERE ur.user_id = (SELECT auth.uid()) AND ur.tenant_id = marketing_ad_spaces.tenant_id
        AND ur.company_id = marketing_ad_spaces.company_id AND ur.role IN ('owner','manager')
        AND public.has_permission((SELECT auth.uid()), marketing_ad_spaces.tenant_id, 'ads.manage')
    )
    AND (branch_id IS NULL OR private.can_access_branch((SELECT auth.uid()), tenant_id, branch_id))
  )
);

DROP POLICY IF EXISTS marketing_ad_spaces_scope_update ON public.marketing_ad_spaces;
CREATE POLICY marketing_ad_spaces_scope_update
ON public.marketing_ad_spaces
AS RESTRICTIVE FOR UPDATE TO authenticated
USING (
  public.is_super_owner((SELECT auth.uid()))
  OR EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id = (SELECT auth.uid()) AND ur.tenant_id = marketing_ad_spaces.tenant_id
      AND ur.role = 'owner' AND ur.company_id IS NULL
  )
  OR (
    company_id IS NOT NULL
    AND EXISTS (
      SELECT 1 FROM public.user_roles ur
      WHERE ur.user_id = (SELECT auth.uid()) AND ur.tenant_id = marketing_ad_spaces.tenant_id
        AND ur.company_id = marketing_ad_spaces.company_id AND ur.role IN ('owner','manager')
        AND public.has_permission((SELECT auth.uid()), marketing_ad_spaces.tenant_id, 'ads.manage')
    )
    AND (branch_id IS NULL OR private.can_access_branch((SELECT auth.uid()), tenant_id, branch_id))
  )
)
WITH CHECK (
  public.is_super_owner((SELECT auth.uid()))
  OR EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id = (SELECT auth.uid()) AND ur.tenant_id = marketing_ad_spaces.tenant_id
      AND ur.role = 'owner' AND ur.company_id IS NULL
  )
  OR (
    company_id IS NOT NULL
    AND EXISTS (
      SELECT 1 FROM public.user_roles ur
      WHERE ur.user_id = (SELECT auth.uid()) AND ur.tenant_id = marketing_ad_spaces.tenant_id
        AND ur.company_id = marketing_ad_spaces.company_id AND ur.role IN ('owner','manager')
        AND public.has_permission((SELECT auth.uid()), marketing_ad_spaces.tenant_id, 'ads.manage')
    )
    AND (branch_id IS NULL OR private.can_access_branch((SELECT auth.uid()), tenant_id, branch_id))
  )
);

DROP POLICY IF EXISTS marketing_ad_spaces_scope_delete ON public.marketing_ad_spaces;
CREATE POLICY marketing_ad_spaces_scope_delete
ON public.marketing_ad_spaces
AS RESTRICTIVE FOR DELETE TO authenticated
USING (
  public.is_super_owner((SELECT auth.uid()))
  OR EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id = (SELECT auth.uid()) AND ur.tenant_id = marketing_ad_spaces.tenant_id
      AND ur.role = 'owner' AND ur.company_id IS NULL
  )
  OR (
    company_id IS NOT NULL
    AND EXISTS (
      SELECT 1 FROM public.user_roles ur
      WHERE ur.user_id = (SELECT auth.uid()) AND ur.tenant_id = marketing_ad_spaces.tenant_id
        AND ur.company_id = marketing_ad_spaces.company_id AND ur.role IN ('owner','manager')
        AND public.has_permission((SELECT auth.uid()), marketing_ad_spaces.tenant_id, 'ads.manage')
    )
    AND (branch_id IS NULL OR private.can_access_branch((SELECT auth.uid()), tenant_id, branch_id))
  )
);

-- A branch-targeted campaign is visible and mutable only inside that branch,
-- in addition to the existing tenant/company restrictive policies.
DROP POLICY IF EXISTS company_scope_marketing_campaigns_branch_select ON public.marketing_campaigns;
CREATE POLICY company_scope_marketing_campaigns_branch_select
ON public.marketing_campaigns
AS RESTRICTIVE FOR SELECT TO authenticated
USING (
  branch_id IS NULL
  OR private.can_access_branch((SELECT auth.uid()), tenant_id, branch_id)
);

DROP POLICY IF EXISTS company_scope_marketing_campaigns_branch_insert ON public.marketing_campaigns;
CREATE POLICY company_scope_marketing_campaigns_branch_insert
ON public.marketing_campaigns
AS RESTRICTIVE FOR INSERT TO authenticated
WITH CHECK (
  branch_id IS NULL
  OR private.can_access_branch((SELECT auth.uid()), tenant_id, branch_id)
);

DROP POLICY IF EXISTS company_scope_marketing_campaigns_branch_update ON public.marketing_campaigns;
CREATE POLICY company_scope_marketing_campaigns_branch_update
ON public.marketing_campaigns
AS RESTRICTIVE FOR UPDATE TO authenticated
USING (
  branch_id IS NULL
  OR private.can_access_branch((SELECT auth.uid()), tenant_id, branch_id)
)
WITH CHECK (
  branch_id IS NULL
  OR private.can_access_branch((SELECT auth.uid()), tenant_id, branch_id)
);

DROP POLICY IF EXISTS company_scope_marketing_campaigns_branch_delete ON public.marketing_campaigns;
CREATE POLICY company_scope_marketing_campaigns_branch_delete
ON public.marketing_campaigns
AS RESTRICTIVE FOR DELETE TO authenticated
USING (
  branch_id IS NULL
  OR private.can_access_branch((SELECT auth.uid()), tenant_id, branch_id)
);

COMMIT;

-- SOURCE MIGRATION: 20261126200000_scope_marketing_analytics_to_branch.sql
-- Keep engagement recording and analytics inside the campaign's branch boundary.
BEGIN;

ALTER TABLE public.marketing_campaign_events
  ADD COLUMN IF NOT EXISTS branch_id uuid
  REFERENCES public.branches(id) ON DELETE RESTRICT;

UPDATE public.marketing_campaign_events e
SET branch_id = c.branch_id
FROM public.marketing_campaigns c
WHERE e.campaign_id = c.id
  AND e.tenant_id = c.tenant_id
  AND e.branch_id IS NULL
  AND c.branch_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS marketing_campaign_events_branch_campaign_idx
  ON public.marketing_campaign_events (tenant_id, branch_id, campaign_id, event_type, event_day)
  WHERE branch_id IS NOT NULL;

CREATE OR REPLACE FUNCTION private.record_marketing_campaign_event(
  _campaign_id uuid,
  _event_type text
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_campaign public.marketing_campaigns%ROWTYPE;
  v_allowed boolean := false;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501';
  END IF;
  IF _event_type NOT IN ('impression', 'click') THEN
    RAISE EXCEPTION 'Unsupported campaign event' USING ERRCODE='22023';
  END IF;

  SELECT * INTO v_campaign
  FROM public.marketing_campaigns mc
  WHERE mc.id = _campaign_id
    AND mc.status = 'active'
    AND (mc.starts_at IS NULL OR mc.starts_at <= now())
    AND (mc.ends_at IS NULL OR mc.ends_at > now());

  IF NOT FOUND THEN
    RETURN false;
  END IF;

  v_allowed :=
    public.is_super_owner(v_uid)
    OR EXISTS (
      SELECT 1 FROM public.user_roles ur
      WHERE ur.user_id = v_uid AND ur.tenant_id = v_campaign.tenant_id
        AND ur.role = 'owner' AND ur.company_id IS NULL
    )
    OR (
      v_campaign.company_id IS NOT NULL
      AND (
        EXISTS (
          SELECT 1 FROM public.user_roles ur
          WHERE ur.user_id = v_uid AND ur.tenant_id = v_campaign.tenant_id
            AND ur.company_id = v_campaign.company_id
        )
        OR EXISTS (
          SELECT 1 FROM public.user_roles ur
          JOIN public.branches b ON b.id = ur.branch_id AND b.tenant_id = ur.tenant_id
          WHERE ur.user_id = v_uid AND ur.tenant_id = v_campaign.tenant_id
            AND b.company_id = v_campaign.company_id
            AND (ur.company_id IS NULL OR ur.company_id = b.company_id)
        )
        OR EXISTS (
          SELECT 1 FROM public.user_roles ur
          JOIN public.departments d ON d.id = ur.department_id AND d.tenant_id = ur.tenant_id
          WHERE ur.user_id = v_uid AND ur.tenant_id = v_campaign.tenant_id
            AND d.company_id = v_campaign.company_id
            AND (ur.company_id IS NULL OR ur.company_id = d.company_id)
        )
      )
    )
    OR (
      v_campaign.company_id IS NULL
      AND (
        v_campaign.created_by IS NULL
        OR EXISTS (SELECT 1 FROM public.super_owners so WHERE so.user_id = v_campaign.created_by)
        OR EXISTS (
          SELECT 1 FROM public.user_roles creator
          WHERE creator.user_id = v_campaign.created_by
            AND creator.tenant_id = v_campaign.tenant_id
            AND creator.role = 'owner' AND creator.company_id IS NULL
        )
      )
      AND private.is_tenant_member(v_uid, v_campaign.tenant_id)
    );

  IF NOT v_allowed THEN
    RAISE EXCEPTION 'Campaign is outside the authenticated user scope' USING ERRCODE='42501';
  END IF;

  IF v_campaign.branch_id IS NOT NULL
     AND NOT private.can_access_branch(v_uid, v_campaign.tenant_id, v_campaign.branch_id) THEN
    RAISE EXCEPTION 'Campaign is outside the authenticated branch scope' USING ERRCODE='42501';
  END IF;

  INSERT INTO public.marketing_campaign_events
    (tenant_id, company_id, branch_id, campaign_id, actor_id, event_type)
  VALUES
    (v_campaign.tenant_id, v_campaign.company_id, v_campaign.branch_id,
     v_campaign.id, v_uid, _event_type)
  ON CONFLICT ON CONSTRAINT marketing_campaign_events_daily_unique DO NOTHING;

  RETURN FOUND;
END;
$function$;

CREATE OR REPLACE FUNCTION private.get_marketing_campaign_analytics(_tenant_id uuid)
RETURNS TABLE (
  campaign_id uuid,
  impressions bigint,
  clicks bigint
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_company_id uuid;
  v_is_super boolean;
  v_is_tenant_owner boolean;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501';
  END IF;

  v_is_super := public.is_super_owner(v_uid);
  v_is_tenant_owner := EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id = v_uid AND ur.tenant_id = _tenant_id
      AND ur.role = 'owner' AND ur.company_id IS NULL
  );
  SELECT ur.company_id INTO v_company_id
  FROM public.user_roles ur
  WHERE ur.user_id = v_uid AND ur.tenant_id = _tenant_id
    AND ur.company_id IS NOT NULL
    AND ur.role IN ('owner','manager')
  ORDER BY ur.company_id
  LIMIT 1;

  IF NOT v_is_super AND NOT v_is_tenant_owner
     AND (v_company_id IS NULL OR NOT public.has_permission(v_uid, _tenant_id, 'ads.manage')) THEN
    RAISE EXCEPTION 'Not authorized to view campaign analytics' USING ERRCODE='42501';
  END IF;

  RETURN QUERY
  SELECT mc.id,
    count(e.id) FILTER (WHERE e.event_type = 'impression')::bigint,
    count(e.id) FILTER (WHERE e.event_type = 'click')::bigint
  FROM public.marketing_campaigns mc
  LEFT JOIN public.marketing_campaign_events e
    ON e.campaign_id = mc.id
   AND e.tenant_id = mc.tenant_id
   AND e.branch_id IS NOT DISTINCT FROM mc.branch_id
  WHERE mc.tenant_id = _tenant_id
    AND (
      v_is_super OR v_is_tenant_owner
      OR mc.company_id = v_company_id
    )
    AND (
      mc.branch_id IS NULL
      OR private.can_access_branch(v_uid, mc.tenant_id, mc.branch_id)
    )
  GROUP BY mc.id;
END;
$function$;

REVOKE ALL ON FUNCTION private.record_marketing_campaign_event(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.record_marketing_campaign_event(uuid, text) TO authenticated, service_role;
REVOKE ALL ON FUNCTION private.get_marketing_campaign_analytics(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.get_marketing_campaign_analytics(uuid) TO authenticated, service_role;

COMMIT;

-- SOURCE MIGRATION: 20261126210000_marketing_advertising_foreign_key_indexes.sql
-- Add covering indexes for the foreign keys introduced by advertising-space
-- and branch-scoped campaign analytics migrations.
BEGIN;

CREATE INDEX IF NOT EXISTS marketing_ad_spaces_company_id_idx
  ON public.marketing_ad_spaces (company_id)
  WHERE company_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS marketing_ad_spaces_branch_id_idx
  ON public.marketing_ad_spaces (branch_id)
  WHERE branch_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS marketing_ad_spaces_created_by_idx
  ON public.marketing_ad_spaces (created_by)
  WHERE created_by IS NOT NULL;

CREATE INDEX IF NOT EXISTS marketing_campaign_events_branch_id_idx
  ON public.marketing_campaign_events (branch_id)
  WHERE branch_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS marketing_campaigns_advertising_space_tenant_idx
  ON public.marketing_campaigns (advertising_space_id, tenant_id)
  WHERE advertising_space_id IS NOT NULL;

COMMIT;

-- SOURCE MIGRATION: 20261126220000_inventory_adjustment_permission_and_branch_guard.sql
-- Require the granular inventory.adjust permission and branch access for manual stock changes.
-- Revoke direct client writes so every balance change creates an inventory transaction.
BEGIN;

DROP POLICY IF EXISTS "Warehouse and admins manage inventory" ON public.inventory;
DROP POLICY IF EXISTS permission_scope_inventory_insert ON public.inventory;
DROP POLICY IF EXISTS permission_scope_inventory_update ON public.inventory;
DROP POLICY IF EXISTS permission_scope_inventory_delete ON public.inventory;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON TABLE public.inventory FROM PUBLIC, anon, authenticated;
GRANT ALL ON TABLE public.inventory TO service_role;

CREATE OR REPLACE FUNCTION private.adjust_inventory_balance(
  _tenant_id uuid,
  _product_id uuid,
  _branch_id uuid,
  _target_quantity numeric,
  _reason text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
DECLARE
  v_actor_id uuid := auth.uid();
  v_current numeric(14,3);
  v_delta numeric(14,3);
BEGIN
  IF v_actor_id IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  IF _tenant_id IS NULL OR _product_id IS NULL OR _branch_id IS NULL
     OR _target_quantity IS NULL OR _target_quantity < 0
     OR _target_quantity > 999999999 OR _target_quantity = 'NaN'::numeric THEN
    RAISE EXCEPTION 'Target inventory quantity is invalid' USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.branches
    WHERE id = _branch_id AND tenant_id = _tenant_id AND is_active = true
  ) THEN
    RAISE EXCEPTION 'Branch does not belong to the requested tenant or is inactive'
      USING ERRCODE = '23503';
  END IF;

  IF NOT (
    public.is_super_owner(v_actor_id)
    OR public.has_permission(v_actor_id, _tenant_id, 'inventory.adjust')
  ) THEN
    RAISE EXCEPTION 'Permission denied: inventory.adjust'
      USING ERRCODE = '42501';
  END IF;

  IF NOT (
    public.is_super_owner(v_actor_id)
    OR private.can_access_branch(v_actor_id, _tenant_id, _branch_id)
  ) THEN
    RAISE EXCEPTION 'You cannot adjust inventory in this branch'
      USING ERRCODE = '42501';
  END IF;

  PERFORM 1
  FROM public.products
  WHERE id = _product_id AND tenant_id = _tenant_id AND is_active = true
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Product does not belong to the requested tenant or is inactive'
      USING ERRCODE = '23503';
  END IF;

  SELECT quantity INTO v_current
  FROM public.inventory
  WHERE tenant_id = _tenant_id AND product_id = _product_id AND branch_id = _branch_id
  FOR UPDATE;
  IF NOT FOUND THEN
    v_current := 0;
  END IF;

  v_delta := _target_quantity - v_current;
  IF v_delta <> 0 THEN
    PERFORM public.apply_stock_change(_tenant_id, _product_id, _branch_id, v_delta);
    INSERT INTO public.inventory_transactions (
      tenant_id, product_id, branch_id, user_id, txn_type, quantity, reason
    ) VALUES (
      _tenant_id, _product_id, _branch_id, v_actor_id, 'adjust', v_delta,
      COALESCE(NULLIF(btrim(_reason), ''), 'تعديل يدوي')
    );
  END IF;
END;
$function$;

CREATE OR REPLACE FUNCTION public.adjust_inventory_balance(
  _tenant_id uuid,
  _product_id uuid,
  _branch_id uuid,
  _target_quantity numeric,
  _reason text
)
RETURNS void
LANGUAGE sql
SECURITY INVOKER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
  SELECT private.adjust_inventory_balance(
    _tenant_id, _product_id, _branch_id, _target_quantity, _reason
  );
$function$;

REVOKE ALL ON FUNCTION private.adjust_inventory_balance(uuid, uuid, uuid, numeric, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.adjust_inventory_balance(uuid, uuid, uuid, numeric, text) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.adjust_inventory_balance(uuid, uuid, uuid, numeric, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.adjust_inventory_balance(uuid, uuid, uuid, numeric, text) TO authenticated, service_role;

COMMIT;
-- END MIGRATION: 20261126220000_inventory_adjustment_permission_and_branch_guard.sql


-- SOURCE MIGRATION: 20261127010000_fix_promotion_gift_eligibility_and_same_sku.sql
-- Fix same-product Buy X Get Y calculations and enforce minimums on eligible items.
-- This is additive and does not rewrite existing sales, invoices, payments, or inventory movements.
BEGIN;

CREATE OR REPLACE FUNCTION private.create_pos_order_with_promotion(
  _tenant_id uuid,
  _branch_id uuid,
  _cashier_id uuid,
  _session_id uuid,
  _discount numeric,
  _customer_id uuid,
  _paid_amount numeric,
  _paid_method public.payment_method,
  _items jsonb,
  _order_type text,
  _table_id uuid,
  _delivery_customer_name text,
  _delivery_customer_phone text,
  _delivery_address text,
  _delivery_fee numeric,
  _promotion_id uuid
)
RETURNS public.sales
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
DECLARE
  v_offer public.promotional_offers%ROWTYPE;
  v_sale public.sales%ROWTYPE;
  v_branch_company uuid;
  v_subtotal numeric(12,2);
  v_eligible_subtotal numeric(12,2);
  v_buy_qty integer := 0;
  v_reward_qty integer := 0;
  v_free_qty integer := 0;
  v_reward_price numeric(12,2) := 0;
  v_promo_discount numeric(12,2) := 0;
  v_total_discount numeric(12,2);
  v_usage_count bigint;
BEGIN
  IF _promotion_id IS NULL THEN
    RETURN private.create_pos_order(
      _tenant_id,_branch_id,_cashier_id,_session_id,_discount,_customer_id,
      _paid_amount,_paid_method,_items,_order_type,_table_id,
      _delivery_customer_name,_delivery_customer_phone,_delivery_address,_delivery_fee
    );
  END IF;

  IF auth.uid() IS NULL OR auth.uid() IS DISTINCT FROM _cashier_id THEN
    RAISE EXCEPTION 'Authenticated cashier identity mismatch' USING ERRCODE='42501';
  END IF;
  IF NOT private.can_access_branch(auth.uid(), _tenant_id, _branch_id) THEN
    RAISE EXCEPTION 'Branch access denied' USING ERRCODE='42501';
  END IF;
  IF _items IS NULL OR jsonb_typeof(_items) IS DISTINCT FROM 'array'
     OR jsonb_array_length(_items)=0 OR jsonb_array_length(_items)>300 THEN
    RAISE EXCEPTION 'Sale must contain between 1 and 300 items' USING ERRCODE='22023';
  END IF;
  IF coalesce(_discount,0)<0 THEN
    RAISE EXCEPTION 'Manual discount cannot be negative' USING ERRCODE='22023';
  END IF;

  SELECT b.company_id INTO v_branch_company
  FROM public.branches b
  WHERE b.id=_branch_id AND b.tenant_id=_tenant_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Branch not found' USING ERRCODE='23503'; END IF;

  SELECT * INTO v_offer
  FROM public.promotional_offers po
  WHERE po.id=_promotion_id
    AND po.tenant_id=_tenant_id
    AND po.status='active'
    AND (po.starts_at IS NULL OR po.starts_at<=now())
    AND (po.ends_at IS NULL OR po.ends_at>now())
    AND (po.branch_id IS NULL OR po.branch_id=_branch_id)
    AND (po.company_id IS NULL OR po.company_id=v_branch_company)
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Promotion is not active or is outside this branch scope' USING ERRCODE='42501'; END IF;

  IF v_offer.usage_limit IS NOT NULL THEN
    SELECT count(*) INTO v_usage_count FROM public.promotion_redemptions pr
    WHERE pr.promotion_id=v_offer.id;
    IF v_usage_count >= v_offer.usage_limit THEN
      RAISE EXCEPTION 'Promotion usage limit has been reached' USING ERRCODE='22023';
    END IF;
  END IF;

  SELECT coalesce(sum(round(p.sale_price * (item->>'quantity')::numeric,2)),0)
  INTO v_subtotal
  FROM jsonb_array_elements(_items) item
  JOIN public.products p ON p.id=(item->>'product_id')::uuid
  WHERE p.tenant_id=_tenant_id AND p.is_active=true;

  SELECT coalesce(sum(round(p.sale_price * (item->>'quantity')::numeric,2)),0)
  INTO v_eligible_subtotal
  FROM jsonb_array_elements(_items) item
  JOIN public.products p ON p.id=(item->>'product_id')::uuid
  WHERE p.tenant_id=_tenant_id AND p.is_active=true
    AND (v_offer.product_id IS NULL OR p.id=v_offer.product_id);

  IF v_subtotal<=0 OR v_eligible_subtotal<=0 THEN
    RAISE EXCEPTION 'Promotion does not apply to the current cart' USING ERRCODE='22023';
  END IF;
  IF v_eligible_subtotal < v_offer.minimum_subtotal THEN
    RAISE EXCEPTION 'Eligible items do not meet the promotion minimum subtotal' USING ERRCODE='22023';
  END IF;
  IF coalesce(_discount,0)<0 OR coalesce(_discount,0)>v_subtotal THEN
    RAISE EXCEPTION 'Manual discount is outside the cart subtotal' USING ERRCODE='22023';
  END IF;

  IF v_offer.offer_type='percentage' THEN
    v_promo_discount := round(v_eligible_subtotal * v_offer.discount_value / 100, 2);
  ELSIF v_offer.offer_type='fixed' THEN
    v_promo_discount := least(v_eligible_subtotal, v_offer.discount_value);
  ELSE
    SELECT coalesce(sum((item->>'quantity')::integer),0) INTO v_buy_qty
    FROM jsonb_array_elements(_items) item
    WHERE (item->>'product_id')::uuid=v_offer.product_id;

    SELECT coalesce(sum((item->>'quantity')::integer),0) INTO v_reward_qty
    FROM jsonb_array_elements(_items) item
    WHERE (item->>'product_id')::uuid=coalesce(v_offer.reward_product_id,v_offer.product_id);

    IF coalesce(v_offer.reward_product_id,v_offer.product_id)=v_offer.product_id THEN
      -- Same-SKU bundles: buy X + get Y are fulfilled in complete (X+Y) bundles.
      v_free_qty := (v_reward_qty / (v_offer.buy_quantity + v_offer.get_quantity)) * v_offer.get_quantity;
    ELSE
      v_free_qty := least(v_reward_qty, (v_buy_qty / v_offer.buy_quantity) * v_offer.get_quantity);
    END IF;
    SELECT p.sale_price INTO v_reward_price
    FROM public.products p
    WHERE p.id=coalesce(v_offer.reward_product_id,v_offer.product_id)
      AND p.tenant_id=_tenant_id AND p.is_active=true;
    v_promo_discount := round(v_free_qty * coalesce(v_reward_price,0),2);
  END IF;

  IF v_offer.max_discount IS NOT NULL THEN
    v_promo_discount := least(v_promo_discount, v_offer.max_discount);
  END IF;
  -- Manual and promotional discounts are separate; cap the promotion to the remaining balance.
  v_promo_discount := least(v_promo_discount, greatest(0, v_subtotal - coalesce(_discount,0)));
  v_total_discount := coalesce(_discount,0) + v_promo_discount;
  IF v_promo_discount<=0 OR v_total_discount>v_subtotal THEN
    RAISE EXCEPTION 'Promotion discount is invalid for this cart' USING ERRCODE='22023';
  END IF;

  v_sale := private.create_pos_order(
    _tenant_id,_branch_id,_cashier_id,_session_id,v_total_discount,_customer_id,
    _paid_amount,_paid_method,_items,_order_type,_table_id,
    _delivery_customer_name,_delivery_customer_phone,_delivery_address,_delivery_fee
  );

  INSERT INTO public.promotion_redemptions
    (tenant_id,company_id,promotion_id,sale_id,branch_id,discount_amount,redeemed_by)
  VALUES
    (_tenant_id,v_offer.company_id,v_offer.id,v_sale.id,_branch_id,v_promo_discount,_cashier_id);

  RETURN v_sale;
END;
$function$;

REVOKE ALL ON FUNCTION private.create_pos_order_with_promotion(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.create_pos_order_with_promotion(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid) TO authenticated;

COMMIT;
-- END MIGRATION: 20261127010000_fix_promotion_gift_eligibility_and_same_sku.sql

-- SOURCE MIGRATION: 20261127020000_ads_multi_branch_targeting_and_placements.sql
-- Extend the existing advertising-space model with multi-branch campaign targeting.
-- This reuses marketing_ad_spaces; it deliberately does not create a parallel placement table.
BEGIN;

ALTER TABLE public.marketing_campaigns
  ADD COLUMN IF NOT EXISTS target_branch_ids uuid[] NOT NULL DEFAULT '{}'::uuid[];

ALTER TABLE public.marketing_campaigns
  DROP CONSTRAINT IF EXISTS marketing_campaigns_placement_check;
ALTER TABLE public.marketing_campaigns
  ADD CONSTRAINT marketing_campaigns_placement_check
  CHECK (placement = ANY (ARRAY[
    'dashboard_banner','dashboard_card','pos_promo',
    'welcome','main','sidebar','offers','in_page'
  ]::text[]));

ALTER TABLE public.marketing_campaigns
  DROP CONSTRAINT IF EXISTS marketing_campaigns_target_branch_ids_limit;
ALTER TABLE public.marketing_campaigns
  ADD CONSTRAINT marketing_campaigns_target_branch_ids_limit
  CHECK (cardinality(target_branch_ids) <= 1000);

ALTER TABLE public.marketing_campaigns
  DROP CONSTRAINT IF EXISTS marketing_campaigns_single_or_multi_branch_target;
ALTER TABLE public.marketing_campaigns
  ADD CONSTRAINT marketing_campaigns_single_or_multi_branch_target
  CHECK (branch_id IS NULL OR cardinality(target_branch_ids) = 0);

CREATE INDEX IF NOT EXISTS marketing_campaigns_target_branch_ids_gin
  ON public.marketing_campaigns USING gin (target_branch_ids);

CREATE OR REPLACE FUNCTION private.validate_marketing_campaign_target_branches()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  target_branch uuid;
BEGIN
  IF cardinality(NEW.target_branch_ids) <>
     cardinality(ARRAY(SELECT DISTINCT unnest(COALESCE(NEW.target_branch_ids, '{}'::uuid[])))) THEN
    RAISE EXCEPTION 'لا يمكن تكرار الفرع المستهدف في الإعلان' USING ERRCODE = '23514';
  END IF;

  FOREACH target_branch IN ARRAY COALESCE(NEW.target_branch_ids, '{}'::uuid[]) LOOP
    IF NOT EXISTS (
      SELECT 1
      FROM public.branches b
      WHERE b.id = target_branch
        AND b.tenant_id = NEW.tenant_id
        AND (NEW.company_id IS NULL OR b.company_id = NEW.company_id)
    ) THEN
      RAISE EXCEPTION 'الفرع المستهدف لا ينتمي إلى نطاق المؤسسة أو الشركة المحددة' USING ERRCODE = '23514';
    END IF;
  END LOOP;

  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION private.validate_marketing_campaign_target_branches() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.validate_marketing_campaign_target_branches() TO authenticated, service_role;

DROP TRIGGER IF EXISTS validate_marketing_campaign_target_branches ON public.marketing_campaigns;
CREATE TRIGGER validate_marketing_campaign_target_branches
BEFORE INSERT OR UPDATE OF tenant_id, company_id, branch_id, target_branch_ids
ON public.marketing_campaigns
FOR EACH ROW EXECUTE FUNCTION private.validate_marketing_campaign_target_branches();

-- A targeted campaign is visible only to users who can access at least one
-- selected branch. Writers must be authorized for every selected branch.
DROP POLICY IF EXISTS company_scope_marketing_campaigns_branch_select ON public.marketing_campaigns;
CREATE POLICY company_scope_marketing_campaigns_branch_select
ON public.marketing_campaigns
AS RESTRICTIVE FOR SELECT TO authenticated
USING (
  (branch_id IS NULL OR private.can_access_branch((SELECT auth.uid()), tenant_id, branch_id))
  AND (
    cardinality(target_branch_ids) = 0
    OR EXISTS (
      SELECT 1
      FROM unnest(target_branch_ids) AS target(branch_id)
      WHERE private.can_access_branch((SELECT auth.uid()), tenant_id, target.branch_id)
    )
  )
);

DROP POLICY IF EXISTS company_scope_marketing_campaigns_branch_insert ON public.marketing_campaigns;
CREATE POLICY company_scope_marketing_campaigns_branch_insert
ON public.marketing_campaigns
AS RESTRICTIVE FOR INSERT TO authenticated
WITH CHECK (
  (branch_id IS NULL OR private.can_access_branch((SELECT auth.uid()), tenant_id, branch_id))
  AND NOT EXISTS (
    SELECT 1
    FROM unnest(target_branch_ids) AS target(branch_id)
    WHERE NOT private.can_access_branch((SELECT auth.uid()), tenant_id, target.branch_id)
  )
);

DROP POLICY IF EXISTS company_scope_marketing_campaigns_branch_update ON public.marketing_campaigns;
CREATE POLICY company_scope_marketing_campaigns_branch_update
ON public.marketing_campaigns
AS RESTRICTIVE FOR UPDATE TO authenticated
USING (
  (branch_id IS NULL OR private.can_access_branch((SELECT auth.uid()), tenant_id, branch_id))
  AND (
    cardinality(target_branch_ids) = 0
    OR EXISTS (
      SELECT 1
      FROM unnest(target_branch_ids) AS target(branch_id)
      WHERE private.can_access_branch((SELECT auth.uid()), tenant_id, target.branch_id)
    )
  )
)
WITH CHECK (
  (branch_id IS NULL OR private.can_access_branch((SELECT auth.uid()), tenant_id, branch_id))
  AND NOT EXISTS (
    SELECT 1
    FROM unnest(target_branch_ids) AS target(branch_id)
    WHERE NOT private.can_access_branch((SELECT auth.uid()), tenant_id, target.branch_id)
  )
);

DROP POLICY IF EXISTS company_scope_marketing_campaigns_branch_delete ON public.marketing_campaigns;
CREATE POLICY company_scope_marketing_campaigns_branch_delete
ON public.marketing_campaigns
AS RESTRICTIVE FOR DELETE TO authenticated
USING (
  (branch_id IS NULL OR private.can_access_branch((SELECT auth.uid()), tenant_id, branch_id))
  AND (
    cardinality(target_branch_ids) = 0
    OR EXISTS (
      SELECT 1
      FROM unnest(target_branch_ids) AS target(branch_id)
      WHERE private.can_access_branch((SELECT auth.uid()), tenant_id, target.branch_id)
    )
  )
);

COMMIT;
-- END MIGRATION: 20261127020000_ads_multi_branch_targeting_and_placements.sql

-- SOURCE MIGRATION: 20261127020001_ads_storage_permission_scope.sql
-- Preserve existing settings-based uploads while allowing the dedicated ads permission.
BEGIN;

CREATE OR REPLACE FUNCTION private.can_manage_company_assets(
  _actor_id uuid,
  _tenant_id uuid,
  _company_id uuid,
  _asset_folder text
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
  SELECT _actor_id = (SELECT auth.uid())
    AND EXISTS (
      SELECT 1
      FROM public.user_roles ur
      JOIN public.companies c
        ON c.id = _company_id
       AND c.tenant_id = _tenant_id
      WHERE ur.user_id = _actor_id
        AND ur.tenant_id = _tenant_id
        AND ur.company_id = _company_id
        AND ur.role IN ('owner', 'manager')
    )
    AND CASE _asset_folder
      WHEN 'branding' THEN public.has_permission(_actor_id, _tenant_id, 'settings.manage')
      WHEN 'marketing' THEN (
        public.has_permission(_actor_id, _tenant_id, 'settings.manage')
        OR public.has_permission(_actor_id, _tenant_id, 'ads.manage')
      )
      WHEN 'products' THEN public.has_permission(_actor_id, _tenant_id, 'products.manage')
      WHEN 'branches' THEN public.has_permission(_actor_id, _tenant_id, 'branches.manage')
      WHEN 'categories' THEN public.has_permission(_actor_id, _tenant_id, 'categories.manage')
      WHEN 'avatars' THEN public.has_permission(_actor_id, _tenant_id, 'hr.employees.manage')
      ELSE false
    END;
$function$;

REVOKE ALL ON FUNCTION private.can_manage_company_assets(uuid, uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.can_manage_company_assets(uuid, uuid, uuid, text) TO authenticated, service_role;

COMMIT;
-- END MIGRATION: 20261127020001_ads_storage_permission_scope.sql

-- SOURCE MIGRATION: 20261127030000_notification_realtime_publication.sql
-- Enable realtime delivery for the existing, RLS-protected notification tables.
-- Do not recreate the publication or alter any existing publication membership.
BEGIN;
DO $migration$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
    IF NOT EXISTS (
      SELECT 1 FROM pg_publication_tables
      WHERE pubname = 'supabase_realtime'
        AND schemaname = 'public'
        AND tablename = 'notifications'
    ) THEN
      ALTER PUBLICATION supabase_realtime ADD TABLE public.notifications;
    END IF;

    IF NOT EXISTS (
      SELECT 1 FROM pg_publication_tables
      WHERE pubname = 'supabase_realtime'
        AND schemaname = 'public'
        AND tablename = 'notification_reads'
    ) THEN
      ALTER PUBLICATION supabase_realtime ADD TABLE public.notification_reads;
    END IF;
  END IF;
END
$migration$;
COMMIT;
-- END MIGRATION: 20261127030000_notification_realtime_publication.sql

-- =====================================================================
-- SOURCE MIGRATION: 20261127040000_low_stock_event_notifications.sql
-- =====================================================================

-- Create low-stock alerts from real inventory threshold crossings.
-- The trigger is transaction-bound to inventory writes and does not mutate stock.
BEGIN;

CREATE OR REPLACE FUNCTION private.notify_on_low_stock()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
DECLARE
  v_product public.products%ROWTYPE;
  v_company_id uuid;
  v_actor_id uuid;
  v_previous_sub text := current_setting('request.jwt.claim.sub', true);
  v_crossed_threshold boolean := false;
BEGIN
  IF NEW.quantity IS NULL THEN
    RETURN NEW;
  END IF;

  SELECT * INTO v_product
  FROM public.products
  WHERE id = NEW.product_id
    AND tenant_id = NEW.tenant_id;

  IF NOT FOUND OR v_product.min_stock IS NULL OR v_product.min_stock <= 0 THEN
    RETURN NEW;
  END IF;

  IF TG_OP = 'INSERT' THEN
    v_crossed_threshold := NEW.quantity <= v_product.min_stock;
  ELSE
    v_crossed_threshold := NEW.quantity <= v_product.min_stock
      AND OLD.quantity > v_product.min_stock;
  END IF;

  IF NOT v_crossed_threshold THEN
    RETURN NEW;
  END IF;

  SELECT b.company_id INTO v_company_id
  FROM public.branches b
  WHERE b.id = NEW.branch_id
    AND b.tenant_id = NEW.tenant_id;

  IF NOT FOUND THEN
    RETURN NEW;
  END IF;

  -- Notifications are ancillary: use a company manager/owner as the audited actor,
  -- and never let an alert failure roll back a valid inventory/POS transaction.
  SELECT ur.user_id
    INTO v_actor_id
  FROM public.user_roles ur
  WHERE ur.tenant_id = NEW.tenant_id
    AND ur.role IN ('owner', 'manager')
    AND (
      ur.company_id = v_company_id
      OR (ur.role = 'owner' AND ur.company_id IS NULL)
    )
  ORDER BY CASE WHEN ur.company_id = v_company_id THEN 0 ELSE 1 END,
           ur.created_at
  LIMIT 1;

  IF v_actor_id IS NULL THEN
    RETURN NEW;
  END IF;

  BEGIN
    PERFORM set_config('request.jwt.claim.sub', v_actor_id::text, true);

    INSERT INTO public.notifications (
      tenant_id, company_id, audience_type, audience_id,
      kind, urgency, title, body, payload, action_path, action_label, created_by
    )
    VALUES (
      NEW.tenant_id,
      v_company_id,
      'branch',
      NEW.branch_id,
      'low_stock',
      CASE WHEN NEW.quantity <= 0 THEN 'critical' ELSE 'urgent' END,
      'تنبيه انخفاض المخزون',
      'المنتج ' || v_product.name || ' وصل إلى ' ||
        trim(to_char(NEW.quantity, 'FM999999999990D999')) ||
        '، والحد الأدنى المحدد ' ||
        trim(to_char(v_product.min_stock, 'FM999999999990D999')) || '.',
      jsonb_build_object(
        'product_id', NEW.product_id,
        'branch_id', NEW.branch_id,
        'quantity', NEW.quantity,
        'min_stock', v_product.min_stock
      ),
      '/inventory',
      'فتح المخزون',
      v_actor_id
    );

    PERFORM set_config('request.jwt.claim.sub', COALESCE(v_previous_sub, ''), true);
  EXCEPTION WHEN OTHERS THEN
    PERFORM set_config('request.jwt.claim.sub', COALESCE(v_previous_sub, ''), true);
    RAISE WARNING 'Low-stock notification was skipped for inventory row %: %', NEW.id, SQLERRM;
  END;

  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION private.notify_on_low_stock() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_notify_on_low_stock ON public.inventory;
CREATE TRIGGER trg_notify_on_low_stock
AFTER INSERT OR UPDATE OF quantity ON public.inventory
FOR EACH ROW
EXECUTE FUNCTION private.notify_on_low_stock();

COMMIT;

-- END MIGRATION: 20261127040000_low_stock_event_notifications.sql

-- =====================================================================
-- SOURCE MIGRATION: 20261127040100_hr_leave_event_notifications.sql
-- =====================================================================

-- Notify HR recipients from real leave-request creation and decision events.
-- Notification delivery is best-effort and never blocks the underlying HR workflow.
BEGIN;

CREATE OR REPLACE FUNCTION private.notify_leave_request_events()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
DECLARE
  v_employee public.employees%ROWTYPE;
  v_company_id uuid;
  v_employee_user_id uuid;
  v_actor_id uuid;
  v_previous_sub text := current_setting('request.jwt.claim.sub', true);
BEGIN
  SELECT * INTO v_employee
  FROM public.employees
  WHERE id = NEW.employee_id
    AND tenant_id = NEW.tenant_id;

  IF NOT FOUND THEN
    RETURN NEW;
  END IF;

  v_employee_user_id := v_employee.user_id;
  IF v_employee.branch_id IS NOT NULL THEN
    SELECT company_id INTO v_company_id
    FROM public.branches
    WHERE id = v_employee.branch_id
      AND tenant_id = NEW.tenant_id;
  END IF;

  -- A company-scoped notification must have a real company and a trusted
  -- owner/manager actor; otherwise skip the alert, not the leave transaction.
  IF v_company_id IS NULL THEN
    RETURN NEW;
  END IF;

  SELECT ur.user_id
    INTO v_actor_id
  FROM public.user_roles ur
  WHERE ur.tenant_id = NEW.tenant_id
    AND ur.role IN ('owner', 'manager')
    AND (
      ur.company_id = v_company_id
      OR (ur.role = 'owner' AND ur.company_id IS NULL)
    )
  ORDER BY CASE WHEN ur.company_id = v_company_id THEN 0 ELSE 1 END,
           ur.created_at
  LIMIT 1;

  IF v_actor_id IS NULL THEN
    RETURN NEW;
  END IF;

  IF TG_OP = 'INSERT' AND NEW.status = 'pending' THEN
    BEGIN
      PERFORM set_config('request.jwt.claim.sub', v_actor_id::text, true);

      INSERT INTO public.notifications (
        tenant_id, company_id, audience_type, kind, urgency,
        title, body, payload, action_path, action_label, created_by
      )
      VALUES
      (
        NEW.tenant_id, v_company_id, 'owner', 'hr_leave_requested', 'normal',
        'طلب إجازة جديد',
        'تم تقديم طلب إجازة جديد يحتاج إلى المراجعة.',
        jsonb_build_object('leave_request_id', NEW.id, 'employee_id', NEW.employee_id),
        '/hr/leaves', 'مراجعة الطلب', v_actor_id
      ),
      (
        NEW.tenant_id, v_company_id, 'manager', 'hr_leave_requested', 'normal',
        'طلب إجازة جديد',
        'تم تقديم طلب إجازة جديد يحتاج إلى المراجعة.',
        jsonb_build_object('leave_request_id', NEW.id, 'employee_id', NEW.employee_id),
        '/hr/leaves', 'مراجعة الطلب', v_actor_id
      );

      PERFORM set_config('request.jwt.claim.sub', COALESCE(v_previous_sub, ''), true);
    EXCEPTION WHEN OTHERS THEN
      PERFORM set_config('request.jwt.claim.sub', COALESCE(v_previous_sub, ''), true);
      RAISE WARNING 'Leave-request notification was skipped for request %: %', NEW.id, SQLERRM;
    END;
  ELSIF TG_OP = 'UPDATE'
    AND OLD.status = 'pending'
    AND NEW.status IN ('approved', 'rejected')
    AND v_employee_user_id IS NOT NULL
    AND EXISTS (
      SELECT 1 FROM public.user_roles ur
      WHERE ur.user_id = v_employee_user_id
        AND ur.tenant_id = NEW.tenant_id
        AND ur.company_id = v_company_id
    )
  THEN
    BEGIN
      PERFORM set_config('request.jwt.claim.sub', v_actor_id::text, true);

      INSERT INTO public.notifications (
        tenant_id, company_id, audience_type, audience_id, kind, urgency,
        title, body, payload, action_path, action_label, created_by
      )
      VALUES (
        NEW.tenant_id,
        v_company_id,
        'user',
        v_employee_user_id,
        CASE WHEN NEW.status = 'approved' THEN 'hr_leave_approved' ELSE 'hr_leave_rejected' END,
        'normal',
        CASE WHEN NEW.status = 'approved' THEN 'تمت الموافقة على طلب الإجازة' ELSE 'تم رفض طلب الإجازة' END,
        CASE WHEN NEW.status = 'approved'
          THEN 'تمت الموافقة على طلب الإجازة المقدم منك.'
          ELSE 'تم رفض طلب الإجازة المقدم منك. يرجى مراجعة التفاصيل مع الإدارة.'
        END,
        jsonb_build_object(
          'leave_request_id', NEW.id,
          'status', NEW.status,
          'start_date', NEW.start_date,
          'end_date', NEW.end_date
        ),
        '/hr/leaves',
        'عرض طلباتي',
        v_actor_id
      );

      PERFORM set_config('request.jwt.claim.sub', COALESCE(v_previous_sub, ''), true);
    EXCEPTION WHEN OTHERS THEN
      PERFORM set_config('request.jwt.claim.sub', COALESCE(v_previous_sub, ''), true);
      RAISE WARNING 'Leave-decision notification was skipped for request %: %', NEW.id, SQLERRM;
    END;
  END IF;

  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION private.notify_leave_request_events() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_notify_leave_request_events ON public.leave_requests;
CREATE TRIGGER trg_notify_leave_request_events
AFTER INSERT OR UPDATE OF status ON public.leave_requests
FOR EACH ROW
EXECUTE FUNCTION private.notify_leave_request_events();

COMMIT;

-- END MIGRATION: 20261127040100_hr_leave_event_notifications.sql

-- =====================================================================
-- SOURCE MIGRATION: 20261127040200_overdue_kitchen_order_notifications.sql
-- =====================================================================

-- Emit one actionable alert when a kitchen order is still not ready 30 minutes after creation.
-- Uses the existing kitchen_orders workflow and notification/RLS pipeline; never mutates orders or sales.
BEGIN;

-- Supabase PostgreSQL ships pg_cron; enable it idempotently so the SLA scanner is actually scheduled.
CREATE EXTENSION IF NOT EXISTS pg_cron;

CREATE OR REPLACE FUNCTION private.emit_overdue_kitchen_order_notifications()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
DECLARE
  v_order record;
  v_actor_id uuid;
  v_previous_sub text := current_setting('request.jwt.claim.sub', true);
  v_created integer := 0;
BEGIN
  FOR v_order IN
    SELECT ko.id, ko.tenant_id, ko.branch_id, ko.sale_id, ko.status,
           ko.created_at, b.company_id, s.invoice_no
    FROM public.kitchen_orders ko
    JOIN public.branches b
      ON b.id = ko.branch_id
     AND b.tenant_id = ko.tenant_id
    LEFT JOIN public.sales s
      ON s.id = ko.sale_id
     AND s.tenant_id = ko.tenant_id
    WHERE ko.created_at <= now() - interval '30 minutes'
      AND b.company_id IS NOT NULL
      -- Use the event timeline, not only the current status: an order that became
      -- ready after minute 30 is still delayed and must not lose its alert.
      -- Cancellation before the deadline ends the preparation SLA without an alert.
      AND NOT EXISTS (
        SELECT 1
        FROM public.kitchen_order_events e
        WHERE e.kitchen_order_id = ko.id
          AND e.new_status IN ('ready', 'cancelled')
          AND e.created_at <= ko.created_at + interval '30 minutes'
      )
      AND NOT EXISTS (
        SELECT 1
        FROM public.notifications n
        WHERE n.tenant_id = ko.tenant_id
          AND n.kind = 'kitchen_order_delayed'
          AND n.payload ->> 'kitchen_order_id' = ko.id::text
      )
    ORDER BY ko.created_at
    LIMIT 500
  LOOP
    -- The existing notification company-scope trigger requires a real actor.
    -- Attribute the system-created alert to an authorized owner/manager in that same company.
    SELECT ur.user_id
      INTO v_actor_id
    FROM public.user_roles ur
    WHERE ur.tenant_id = v_order.tenant_id
      AND ur.role IN ('owner', 'manager')
      AND (
        ur.company_id = v_order.company_id
        OR (ur.role = 'owner' AND ur.company_id IS NULL)
      )
    ORDER BY CASE WHEN ur.company_id = v_order.company_id THEN 0 ELSE 1 END,
             ur.created_at
    LIMIT 1;

    IF v_actor_id IS NULL THEN
      CONTINUE;
    END IF;

    PERFORM set_config('request.jwt.claim.sub', v_actor_id::text, true);

    INSERT INTO public.notifications (
      tenant_id, company_id, audience_type, audience_id,
      kind, urgency, title, body, payload, action_path, action_label
    )
    VALUES (
      v_order.tenant_id,
      v_order.company_id,
      'branch',
      v_order.branch_id,
      'kitchen_order_delayed',
      'urgent',
      'تنبيه تأخر تجهيز الطلب',
      'الطلب رقم ' || COALESCE(v_order.invoice_no::text, '—') ||
        ' لم يصبح جاهزاً خلال 30 دقيقة من إنشائه.',
      jsonb_build_object(
        'kitchen_order_id', v_order.id,
        'sale_id', v_order.sale_id,
        'branch_id', v_order.branch_id,
        'status', v_order.status,
        'created_at', v_order.created_at,
        'delay_minutes', 30
      ),
      '/kitchen',
      'فتح شاشة المطبخ'
    );

    v_created := v_created + 1;
  END LOOP;

  PERFORM set_config('request.jwt.claim.sub', COALESCE(v_previous_sub, ''), true);
  RETURN v_created;
EXCEPTION WHEN OTHERS THEN
  PERFORM set_config('request.jwt.claim.sub', COALESCE(v_previous_sub, ''), true);
  RAISE;
END;
$function$;

REVOKE ALL ON FUNCTION private.emit_overdue_kitchen_order_notifications()
  FROM PUBLIC, anon, authenticated;

-- Supabase installations with pg_cron run the idempotent scanner every minute.
-- If pg_cron is not installed, the migration remains safe and reports that scheduling
-- must be enabled before delayed notifications can run.
DO $schedule$
DECLARE
  v_job_id bigint;
BEGIN
  IF to_regclass('cron.job') IS NOT NULL
     AND to_regprocedure('cron.schedule(text,text,text)') IS NOT NULL
     AND to_regprocedure('cron.unschedule(bigint)') IS NOT NULL THEN
    EXECUTE
      'SELECT cron.unschedule(jobid) FROM cron.job WHERE jobname = $1'
      USING 'notify-overdue-kitchen-orders';

    EXECUTE
      'SELECT cron.schedule($1, $2, $3)'
      INTO v_job_id
      USING 'notify-overdue-kitchen-orders',
            '* * * * *',
            'SELECT private.emit_overdue_kitchen_order_notifications();';
  ELSE
    RAISE NOTICE 'pg_cron is not installed; overdue kitchen-order notifications are not scheduled.';
  END IF;
END
$schedule$;

COMMIT;

-- END MIGRATION: 20261127040200_overdue_kitchen_order_notifications.sql

-- =====================================================================
-- SOURCE MIGRATION: 20261127040300_customer_invoice_event_notifications.sql
-- =====================================================================

-- Notify company management about actual customer-credit invoice and collection events.
-- This uses the existing sales/customer_payments ledger and notifications table.
-- It does not invent invoice due dates or modify financial records.
BEGIN;

CREATE OR REPLACE FUNCTION private.notify_on_customer_credit_invoice()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
DECLARE
  v_company_id uuid;
  v_actor_id uuid;
  v_previous_sub text := current_setting('request.jwt.claim.sub', true);
BEGIN
  IF NEW.status <> 'completed'
     OR NEW.customer_id IS NULL
     OR NEW.payment_method NOT IN ('credit', 'mixed') THEN
    RETURN NEW;
  END IF;

  SELECT b.company_id
    INTO v_company_id
  FROM public.branches b
  WHERE b.id = NEW.branch_id
    AND b.tenant_id = NEW.tenant_id;

  IF v_company_id IS NULL THEN
    RETURN NEW;
  END IF;

  SELECT ur.user_id
    INTO v_actor_id
  FROM public.user_roles ur
  WHERE ur.tenant_id = NEW.tenant_id
    AND ur.role IN ('owner', 'manager')
    AND (
      ur.company_id = v_company_id
      OR (ur.role = 'owner' AND ur.company_id IS NULL)
    )
  ORDER BY CASE WHEN ur.company_id = v_company_id THEN 0 ELSE 1 END,
           ur.created_at
  LIMIT 1;

  IF v_actor_id IS NULL THEN
    RETURN NEW;
  END IF;

  -- The existing notification company-scope trigger requires an owner/manager actor.
  PERFORM set_config('request.jwt.claim.sub', v_actor_id::text, true);

  INSERT INTO public.notifications (
    tenant_id, company_id, audience_type, kind, urgency,
    title, body, payload, action_path, action_label, created_by
  )
  VALUES
  (
    NEW.tenant_id, v_company_id, 'owner', 'customer_credit_invoice_issued', 'urgent',
    'فاتورة عميل آجلة أو جزئية',
    'تم إصدار الفاتورة رقم ' || NEW.invoice_no::text ||
      ' للعميل مع وجود رصيد مستحق.',
    jsonb_build_object(
      'sale_id', NEW.id,
      'invoice_no', NEW.invoice_no,
      'customer_id', NEW.customer_id,
      'branch_id', NEW.branch_id,
      'total', NEW.total,
      'payment_method', NEW.payment_method
    ),
    '/sales/' || NEW.id::text,
    'عرض الفاتورة',
    v_actor_id
  ),
  (
    NEW.tenant_id, v_company_id, 'manager', 'customer_credit_invoice_issued', 'urgent',
    'فاتورة عميل آجلة أو جزئية',
    'تم إصدار الفاتورة رقم ' || NEW.invoice_no::text ||
      ' للعميل مع وجود رصيد مستحق.',
    jsonb_build_object(
      'sale_id', NEW.id,
      'invoice_no', NEW.invoice_no,
      'customer_id', NEW.customer_id,
      'branch_id', NEW.branch_id,
      'total', NEW.total,
      'payment_method', NEW.payment_method
    ),
    '/sales/' || NEW.id::text,
    'عرض الفاتورة',
    v_actor_id
  );

  PERFORM set_config('request.jwt.claim.sub', COALESCE(v_previous_sub, ''), true);
  RETURN NEW;
EXCEPTION WHEN OTHERS THEN
  PERFORM set_config('request.jwt.claim.sub', COALESCE(v_previous_sub, ''), true);
  RAISE WARNING 'Customer invoice notification was skipped for sale/payment event: %', SQLERRM;
  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION private.notify_on_customer_credit_invoice()
  FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_notify_customer_credit_invoice ON public.sales;
CREATE TRIGGER trg_notify_customer_credit_invoice
AFTER INSERT ON public.sales
FOR EACH ROW
EXECUTE FUNCTION private.notify_on_customer_credit_invoice();


CREATE OR REPLACE FUNCTION private.notify_on_customer_invoice_collection()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
DECLARE
  v_sale record;
  v_actor_id uuid;
  v_paid numeric(14,2);
  v_refunded numeric(14,2);
  v_remaining numeric(14,2);
  v_previous_sub text := current_setting('request.jwt.claim.sub', true);
  v_kind text;
  v_title text;
  v_body text;
BEGIN
  SELECT s.id, s.tenant_id, s.branch_id, s.invoice_no, s.total,
         b.company_id
    INTO v_sale
  FROM public.sales s
  JOIN public.branches b
    ON b.id = s.branch_id
   AND b.tenant_id = s.tenant_id
  WHERE s.id = NEW.sale_id
    AND s.tenant_id = NEW.tenant_id
    AND s.customer_id = NEW.customer_id
    AND s.status = 'completed';

  IF NOT FOUND OR v_sale.company_id IS NULL THEN
    RETURN NEW;
  END IF;

  SELECT
    COALESCE((SELECT sum(p.amount) FROM public.payments p
              WHERE p.sale_id = v_sale.id AND p.tenant_id = v_sale.tenant_id), 0)
    + COALESCE((SELECT sum(cp.amount) FROM public.customer_payments cp
                WHERE cp.sale_id = v_sale.id AND cp.tenant_id = v_sale.tenant_id), 0)
    INTO v_paid;

  SELECT COALESCE(sum(r.total), 0)
    INTO v_refunded
  FROM public.sale_refunds r
  WHERE r.sale_id = v_sale.id
    AND r.tenant_id = v_sale.tenant_id;

  v_remaining := greatest(round(v_sale.total - v_paid - v_refunded, 2), 0);

  SELECT ur.user_id
    INTO v_actor_id
  FROM public.user_roles ur
  WHERE ur.tenant_id = v_sale.tenant_id
    AND ur.role IN ('owner', 'manager')
    AND (
      ur.company_id = v_sale.company_id
      OR (ur.role = 'owner' AND ur.company_id IS NULL)
    )
  ORDER BY CASE WHEN ur.company_id = v_sale.company_id THEN 0 ELSE 1 END,
           ur.created_at
  LIMIT 1;

  IF v_actor_id IS NULL THEN
    RETURN NEW;
  END IF;

  IF v_remaining <= 0 THEN
    v_kind := 'customer_invoice_balance_cleared';
    v_title := 'تم إغلاق رصيد الفاتورة';
    v_body := 'اكتمل تسوية رصيد الفاتورة رقم ' || v_sale.invoice_no::text || '.';
  ELSE
    v_kind := 'customer_invoice_payment_received';
    v_title := 'تم استلام دفعة على فاتورة';
    v_body := 'تم استلام دفعة بقيمة ' ||
      trim(to_char(NEW.amount, 'FM999999999990D00')) ||
      ' على الفاتورة رقم ' || v_sale.invoice_no::text ||
      '، والمتبقي ' || trim(to_char(v_remaining, 'FM999999999990D00')) || '.';
  END IF;

  PERFORM set_config('request.jwt.claim.sub', v_actor_id::text, true);

  INSERT INTO public.notifications (
    tenant_id, company_id, audience_type, kind, urgency,
    title, body, payload, action_path, action_label, created_by
  )
  VALUES
  (
    v_sale.tenant_id, v_sale.company_id, 'owner', v_kind, 'normal',
    v_title, v_body,
    jsonb_build_object(
      'sale_id', v_sale.id,
      'invoice_no', v_sale.invoice_no,
      'customer_payment_id', NEW.id,
      'branch_id', v_sale.branch_id,
      'payment_amount', NEW.amount,
      'remaining_balance', v_remaining
    ),
    '/sales/' || v_sale.id::text,
    'عرض الفاتورة',
    v_actor_id
  ),
  (
    v_sale.tenant_id, v_sale.company_id, 'manager', v_kind, 'normal',
    v_title, v_body,
    jsonb_build_object(
      'sale_id', v_sale.id,
      'invoice_no', v_sale.invoice_no,
      'customer_payment_id', NEW.id,
      'branch_id', v_sale.branch_id,
      'payment_amount', NEW.amount,
      'remaining_balance', v_remaining
    ),
    '/sales/' || v_sale.id::text,
    'عرض الفاتورة',
    v_actor_id
  );

  PERFORM set_config('request.jwt.claim.sub', COALESCE(v_previous_sub, ''), true);
  RETURN NEW;
EXCEPTION WHEN OTHERS THEN
  PERFORM set_config('request.jwt.claim.sub', COALESCE(v_previous_sub, ''), true);
  RAISE WARNING 'Customer invoice notification was skipped for sale/payment event: %', SQLERRM;
  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION private.notify_on_customer_invoice_collection()
  FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_notify_customer_invoice_collection ON public.customer_payments;
CREATE TRIGGER trg_notify_customer_invoice_collection
AFTER INSERT ON public.customer_payments
FOR EACH ROW
EXECUTE FUNCTION private.notify_on_customer_invoice_collection();

COMMIT;

-- END MIGRATION: 20261127040300_customer_invoice_event_notifications.sql

-- =====================================================================
-- SOURCE MIGRATION: 20261127040400_notification_scope_archive_and_missing_sources.sql
-- =====================================================================

-- Stage 10 hardening: enforce recipient visibility at the database boundary,
-- add per-user archive state, and connect the remaining real event sources.
-- No financial, stock, or production data is changed by this migration.
BEGIN;

-- Per-user archive state lives beside the existing read receipt. Existing rows
-- remain valid and unarchived by default.
ALTER TABLE public.notification_reads
  ADD COLUMN IF NOT EXISTS archived_at timestamptz;

CREATE INDEX IF NOT EXISTS notification_reads_user_archived_idx
  ON public.notification_reads (user_id, archived_at, notification_id);

-- One canonical visibility predicate is shared by notification reads and receipts.
-- SECURITY DEFINER is required to inspect the parent notification without RLS
-- recursion; auth.uid() is always taken from the caller, never from an argument.
CREATE OR REPLACE FUNCTION private.can_read_notification(_notification_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
  SELECT EXISTS (
    SELECT 1
    FROM public.notifications n
    WHERE n.id = _notification_id
      AND auth.uid() IS NOT NULL
      AND (
        private.is_super_owner(auth.uid())
        OR (
          private.is_tenant_member(auth.uid(), n.tenant_id)
          AND private.has_permission(auth.uid(), n.tenant_id, 'notifications.view')
          AND (
            n.company_id IS NULL
            OR EXISTS (
              SELECT 1 FROM public.user_roles ur
              WHERE ur.user_id = auth.uid()
                AND ur.tenant_id = n.tenant_id
                AND ur.role = 'owner'
                AND ur.company_id IS NULL
            )
            OR EXISTS (
              SELECT 1 FROM public.user_roles ur
              WHERE ur.user_id = auth.uid()
                AND ur.tenant_id = n.tenant_id
                AND ur.company_id = n.company_id
            )
          )
          AND CASE n.audience_type
            WHEN 'all' THEN true
            WHEN 'owner' THEN EXISTS (
              SELECT 1 FROM public.user_roles ur
              WHERE ur.user_id = auth.uid()
                AND ur.tenant_id = n.tenant_id
                AND ur.role = 'owner'
                AND (ur.company_id = n.company_id OR ur.company_id IS NULL)
            )
            WHEN 'manager' THEN EXISTS (
              SELECT 1 FROM public.user_roles ur
              WHERE ur.user_id = auth.uid()
                AND ur.tenant_id = n.tenant_id
                AND (ur.role = 'manager' OR (ur.role = 'owner' AND ur.company_id IS NULL))
                AND (ur.company_id = n.company_id OR ur.company_id IS NULL)
            )
            WHEN 'user' THEN n.audience_id = auth.uid()
            WHEN 'branch' THEN private.can_access_branch(auth.uid(), n.tenant_id, n.audience_id)
            WHEN 'department' THEN EXISTS (
              SELECT 1
              FROM public.departments d
              WHERE d.id = n.audience_id
                AND d.tenant_id = n.tenant_id
                AND (
                  EXISTS (
                    SELECT 1 FROM public.user_roles ur
                    WHERE ur.user_id = auth.uid()
                      AND ur.tenant_id = n.tenant_id
                      AND ur.department_id = d.id
                      AND (ur.company_id IS NULL OR ur.company_id = d.company_id)
                  )
                  OR EXISTS (
                    SELECT 1 FROM public.user_roles ur
                    WHERE ur.user_id = auth.uid()
                      AND ur.tenant_id = n.tenant_id
                      AND ur.role IN ('owner','manager')
                      AND (ur.company_id = d.company_id OR (ur.role = 'owner' AND ur.company_id IS NULL))
                  )
                )
            )
            ELSE false
          END
          AND CASE n.kind
            WHEN 'sale_recorded' THEN private.has_permission(auth.uid(), n.tenant_id, 'sales.view')
            WHEN 'sale_status_changed' THEN private.has_permission(auth.uid(), n.tenant_id, 'sales.view')
            WHEN 'kitchen_order_ready' THEN private.has_permission(auth.uid(), n.tenant_id, 'kitchen.view')
            WHEN 'kitchen_order_delayed' THEN private.has_permission(auth.uid(), n.tenant_id, 'kitchen.view')
            WHEN 'low_stock' THEN private.has_permission(auth.uid(), n.tenant_id, 'inventory.view')
            WHEN 'customer_credit_invoice_issued' THEN private.has_permission(auth.uid(), n.tenant_id, 'sales.view')
            WHEN 'customer_invoice_payment_received' THEN private.has_permission(auth.uid(), n.tenant_id, 'sales.view')
            WHEN 'customer_invoice_balance_cleared' THEN private.has_permission(auth.uid(), n.tenant_id, 'sales.view')
            WHEN 'hr_leave_requested' THEN private.has_permission(auth.uid(), n.tenant_id, 'hr.leaves.view')
            WHEN 'campaign_activated' THEN private.has_permission(auth.uid(), n.tenant_id, 'ads.manage')
            WHEN 'promotion_activated' THEN private.has_permission(auth.uid(), n.tenant_id, 'promotions.manage')
            WHEN 'admin_account_status_changed' THEN private.has_permission(auth.uid(), n.tenant_id, 'users.view')
            ELSE true
          END
        )
      )
  );
$function$;

REVOKE ALL ON FUNCTION private.can_read_notification(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.can_read_notification(uuid) TO authenticated, service_role;

-- Administrative writes are also consolidated into a single company-scoped
-- predicate. PostgreSQL combines permissive policies with OR, so retaining
-- legacy admin/permission policies here would re-open cross-company writes.
CREATE OR REPLACE FUNCTION private.can_manage_notification_scope(
  _tenant_id uuid,
  _company_id uuid
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
  SELECT auth.uid() IS NOT NULL
    AND (
      private.is_super_owner(auth.uid())
      OR EXISTS (
        SELECT 1 FROM public.user_roles ur
        WHERE ur.user_id = auth.uid()
          AND ur.tenant_id = _tenant_id
          AND ur.role = 'owner'
          AND ur.company_id IS NULL
      )
      OR (
        _company_id IS NOT NULL
        AND private.has_permission(auth.uid(), _tenant_id, 'notifications.manage')
        AND EXISTS (
          SELECT 1 FROM public.user_roles ur
          WHERE ur.user_id = auth.uid()
            AND ur.tenant_id = _tenant_id
            AND ur.company_id = _company_id
            AND ur.role IN ('owner','manager')
        )
      )
    );
$function$;

REVOKE ALL ON FUNCTION private.can_manage_notification_scope(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.can_manage_notification_scope(uuid, uuid) TO authenticated, service_role;

DROP POLICY IF EXISTS company_scope_notifications_insert ON public.notifications;
DROP POLICY IF EXISTS company_scope_notifications_update ON public.notifications;
DROP POLICY IF EXISTS company_scope_notifications_delete ON public.notifications;
DROP POLICY IF EXISTS "notifications_admin_write" ON public.notifications;
DROP POLICY IF EXISTS notifications_admin_insert ON public.notifications;
DROP POLICY IF EXISTS notifications_admin_update ON public.notifications;
DROP POLICY IF EXISTS notifications_admin_delete ON public.notifications;
DROP POLICY IF EXISTS permission_gate_notifications_insert ON public.notifications;
DROP POLICY IF EXISTS permission_gate_notifications_update ON public.notifications;
DROP POLICY IF EXISTS permission_gate_notifications_delete ON public.notifications;

CREATE POLICY notifications_insert_scoped
  ON public.notifications FOR INSERT TO authenticated
  WITH CHECK (private.can_manage_notification_scope(tenant_id, company_id));

CREATE POLICY notifications_update_scoped
  ON public.notifications FOR UPDATE TO authenticated
  USING (private.can_manage_notification_scope(tenant_id, company_id))
  WITH CHECK (private.can_manage_notification_scope(tenant_id, company_id));

CREATE POLICY notifications_delete_scoped
  ON public.notifications FOR DELETE TO authenticated
  USING (private.can_manage_notification_scope(tenant_id, company_id));


-- Remove permissive SELECT policies whose OR-combination previously allowed
-- same-company users to bypass audience and notification permission checks.
DROP POLICY IF EXISTS company_scope_notifications_select ON public.notifications;
DROP POLICY IF EXISTS notifications_read ON public.notifications;
DROP POLICY IF EXISTS permission_gate_notifications_select ON public.notifications;
CREATE POLICY notifications_select_scoped
  ON public.notifications FOR SELECT TO authenticated
  USING (private.can_read_notification(id));

-- Receipt ownership alone is not enough: a user must be an authorized recipient
-- of the parent notification before reading, creating, updating, or deleting a receipt.
DROP POLICY IF EXISTS "Users read own notification receipts" ON public.notification_reads;
DROP POLICY IF EXISTS permission_gate_notification_reads_select ON public.notification_reads;
DROP POLICY IF EXISTS "Users create own notification receipts" ON public.notification_reads;
DROP POLICY IF EXISTS permission_gate_notification_reads_insert ON public.notification_reads;
DROP POLICY IF EXISTS "Users update own notification receipts" ON public.notification_reads;
DROP POLICY IF EXISTS permission_gate_notification_reads_update ON public.notification_reads;
DROP POLICY IF EXISTS "users delete own notification receipts" ON public.notification_reads;
DROP POLICY IF EXISTS permission_gate_notification_reads_delete ON public.notification_reads;

CREATE POLICY notification_reads_select_scoped
  ON public.notification_reads FOR SELECT TO authenticated
  USING (user_id = auth.uid() AND private.can_read_notification(notification_id));

CREATE POLICY notification_reads_insert_scoped
  ON public.notification_reads FOR INSERT TO authenticated
  WITH CHECK (user_id = auth.uid() AND private.can_read_notification(notification_id));

CREATE POLICY notification_reads_update_scoped
  ON public.notification_reads FOR UPDATE TO authenticated
  USING (user_id = auth.uid() AND private.can_read_notification(notification_id))
  WITH CHECK (user_id = auth.uid() AND private.can_read_notification(notification_id));

CREATE POLICY notification_reads_delete_scoped
  ON public.notification_reads FOR DELETE TO authenticated
  USING (user_id = auth.uid() AND private.can_read_notification(notification_id));

-- Event-level idempotency keys prevent duplicate notifications under concurrent
-- trigger execution/retries. The source row remains the authoritative event.
CREATE UNIQUE INDEX IF NOT EXISTS notifications_sale_event_dedupe_idx
  ON public.notifications (tenant_id, kind, (payload ->> 'sale_id'), (payload ->> 'status'))
  WHERE kind IN ('sale_recorded','sale_status_changed');

CREATE UNIQUE INDEX IF NOT EXISTS notifications_campaign_event_dedupe_idx
  ON public.notifications (tenant_id, kind, (payload ->> 'campaign_id'))
  WHERE kind = 'campaign_activated';

CREATE UNIQUE INDEX IF NOT EXISTS notifications_offer_event_dedupe_idx
  ON public.notifications (tenant_id, kind, (payload ->> 'offer_id'))
  WHERE kind = 'promotion_activated';

CREATE UNIQUE INDEX IF NOT EXISTS notifications_profile_event_dedupe_idx
  ON public.notifications (tenant_id, kind, (payload ->> 'profile_id'), (payload ->> 'status'), (payload ->> 'event_at'))
  WHERE kind = 'admin_account_status_changed';

-- Completed sales and terminal sale-state transitions create non-financial
-- operational alerts. No totals, payment details, customer PII, or ledger rows
-- are copied into the notification payload.
CREATE OR REPLACE FUNCTION private.notify_sale_operational_events()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
DECLARE
  v_company_id uuid;
  v_actor_id uuid;
  v_kind text;
  v_audience text;
  v_title text;
  v_body text;
  v_previous_sub text := current_setting('request.jwt.claim.sub', true);
BEGIN
  IF TG_OP = 'INSERT' AND NEW.status::text = 'completed' THEN
    v_kind := 'sale_recorded';
    v_audience := 'branch';
    v_title := 'تم تسجيل عملية بيع جديدة';
    v_body := 'تم تسجيل الطلب رقم ' || NEW.invoice_no::text || ' في الفرع.';
  ELSIF TG_OP = 'UPDATE'
    AND OLD.status IS DISTINCT FROM NEW.status
    AND NEW.status::text IN ('refunded','void') THEN
    v_kind := 'sale_status_changed';
    v_audience := 'manager';
    v_title := CASE WHEN NEW.status::text = 'refunded' THEN 'تم تسجيل مرتجع بيع' ELSE 'تم إلغاء عملية بيع' END;
    v_body := 'تغيرت حالة الطلب رقم ' || NEW.invoice_no::text || '.';
  ELSE
    RETURN NEW;
  END IF;

  SELECT b.company_id INTO v_company_id
  FROM public.branches b
  WHERE b.id = NEW.branch_id AND b.tenant_id = NEW.tenant_id;
  IF v_company_id IS NULL THEN RETURN NEW; END IF;

  SELECT ur.user_id INTO v_actor_id
  FROM public.user_roles ur
  WHERE ur.tenant_id = NEW.tenant_id
    AND ur.role IN ('owner','manager')
    AND (ur.company_id = v_company_id OR (ur.role = 'owner' AND ur.company_id IS NULL))
  ORDER BY CASE WHEN ur.role = 'owner' THEN 0 ELSE 1 END, ur.created_at
  LIMIT 1;
  IF v_actor_id IS NULL THEN RETURN NEW; END IF;

  BEGIN
    PERFORM set_config('request.jwt.claim.sub', v_actor_id::text, true);
    INSERT INTO public.notifications (
      tenant_id, company_id, audience_type, audience_id, kind, urgency,
      title, body, payload, action_path, action_label, created_by
    )
    VALUES (
      NEW.tenant_id, v_company_id, v_audience,
      CASE WHEN v_audience = 'branch' THEN NEW.branch_id ELSE NULL END,
      v_kind, 'normal', v_title, v_body,
      jsonb_build_object('sale_id', NEW.id, 'invoice_no', NEW.invoice_no,
                         'branch_id', NEW.branch_id, 'status', NEW.status::text),
      '/sales/' || NEW.id::text, 'عرض العملية', v_actor_id
    )
    ON CONFLICT DO NOTHING;
    PERFORM set_config('request.jwt.claim.sub', COALESCE(v_previous_sub, ''), true);
  EXCEPTION WHEN OTHERS THEN
    PERFORM set_config('request.jwt.claim.sub', COALESCE(v_previous_sub, ''), true);
    RAISE WARNING 'Sale notification skipped for sale %: %', NEW.id, SQLERRM;
  END;
  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION private.notify_sale_operational_events() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS trg_notify_sale_operational_events ON public.sales;
CREATE TRIGGER trg_notify_sale_operational_events
AFTER INSERT OR UPDATE OF status ON public.sales
FOR EACH ROW EXECUTE FUNCTION private.notify_sale_operational_events();

-- Notify company managers only when a campaign actually becomes active.
CREATE OR REPLACE FUNCTION private.notify_campaign_activation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
DECLARE
  v_actor_id uuid;
  v_previous_sub text := current_setting('request.jwt.claim.sub', true);
BEGIN
  IF NEW.status <> 'active' OR (TG_OP = 'UPDATE' AND OLD.status IS NOT DISTINCT FROM NEW.status) THEN
    RETURN NEW;
  END IF;
  IF NEW.company_id IS NULL THEN RETURN NEW; END IF;

  SELECT ur.user_id INTO v_actor_id
  FROM public.user_roles ur
  WHERE ur.tenant_id = NEW.tenant_id
    AND ur.role IN ('owner','manager')
    AND (ur.company_id = NEW.company_id OR (ur.role = 'owner' AND ur.company_id IS NULL))
  ORDER BY CASE WHEN ur.role = 'owner' THEN 0 ELSE 1 END, ur.created_at
  LIMIT 1;
  IF v_actor_id IS NULL THEN RETURN NEW; END IF;

  BEGIN
    PERFORM set_config('request.jwt.claim.sub', v_actor_id::text, true);
    INSERT INTO public.notifications (
      tenant_id, company_id, audience_type, kind, urgency,
      title, body, payload, action_path, action_label, created_by
    )
    VALUES (
      NEW.tenant_id, NEW.company_id, 'manager', 'campaign_activated', 'normal',
      'تم تفعيل حملة تسويقية',
      'أصبحت الحملة «' || NEW.title || '» نشطة.',
      jsonb_build_object('campaign_id', NEW.id, 'starts_at', NEW.starts_at, 'ends_at', NEW.ends_at),
      '/ads', 'إدارة الحملات', v_actor_id
    )
    ON CONFLICT DO NOTHING;
    PERFORM set_config('request.jwt.claim.sub', COALESCE(v_previous_sub, ''), true);
  EXCEPTION WHEN OTHERS THEN
    PERFORM set_config('request.jwt.claim.sub', COALESCE(v_previous_sub, ''), true);
    RAISE WARNING 'Campaign notification skipped for campaign %: %', NEW.id, SQLERRM;
  END;
  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION private.notify_campaign_activation() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS trg_notify_campaign_activation ON public.marketing_campaigns;
CREATE TRIGGER trg_notify_campaign_activation
AFTER INSERT OR UPDATE OF status ON public.marketing_campaigns
FOR EACH ROW EXECUTE FUNCTION private.notify_campaign_activation();

-- Promotional offers use the real active transition and their existing company/
-- branch scope. Branch-targeted offers are only visible to members of that branch.
CREATE OR REPLACE FUNCTION private.notify_promotion_activation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
DECLARE
  v_company_id uuid;
  v_actor_id uuid;
  v_audience text;
  v_previous_sub text := current_setting('request.jwt.claim.sub', true);
BEGIN
  IF NEW.status <> 'active' OR (TG_OP = 'UPDATE' AND OLD.status IS NOT DISTINCT FROM NEW.status) THEN
    RETURN NEW;
  END IF;

  v_company_id := NEW.company_id;
  IF v_company_id IS NULL AND NEW.branch_id IS NOT NULL THEN
    SELECT b.company_id INTO v_company_id
    FROM public.branches b
    WHERE b.id = NEW.branch_id AND b.tenant_id = NEW.tenant_id;
  END IF;
  IF v_company_id IS NULL THEN RETURN NEW; END IF;

  SELECT ur.user_id INTO v_actor_id
  FROM public.user_roles ur
  WHERE ur.tenant_id = NEW.tenant_id AND ur.company_id = v_company_id
    AND ur.role IN ('owner','manager')
  ORDER BY CASE WHEN ur.role = 'owner' THEN 0 ELSE 1 END, ur.created_at
  LIMIT 1;
  IF v_actor_id IS NULL THEN RETURN NEW; END IF;

  v_audience := CASE WHEN NEW.branch_id IS NULL THEN 'manager' ELSE 'branch' END;
  BEGIN
    PERFORM set_config('request.jwt.claim.sub', v_actor_id::text, true);
    INSERT INTO public.notifications (
      tenant_id, company_id, audience_type, audience_id, kind, urgency,
      title, body, payload, action_path, action_label, created_by
    )
    VALUES (
      NEW.tenant_id, v_company_id, v_audience, NEW.branch_id,
      'promotion_activated', 'normal',
      'تم تفعيل عرض ترويجي',
      'أصبح العرض «' || NEW.name || '» نشطاً.',
      jsonb_build_object('offer_id', NEW.id, 'branch_id', NEW.branch_id),
      '/promotions', 'إدارة العروض', v_actor_id
    )
    ON CONFLICT DO NOTHING;
    PERFORM set_config('request.jwt.claim.sub', COALESCE(v_previous_sub, ''), true);
  EXCEPTION WHEN OTHERS THEN
    PERFORM set_config('request.jwt.claim.sub', COALESCE(v_previous_sub, ''), true);
    RAISE WARNING 'Promotion notification skipped for offer %: %', NEW.id, SQLERRM;
  END;
  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION private.notify_promotion_activation() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS trg_notify_promotion_activation ON public.promotional_offers;
CREATE TRIGGER trg_notify_promotion_activation
AFTER INSERT OR UPDATE OF status ON public.promotional_offers
FOR EACH ROW EXECUTE FUNCTION private.notify_promotion_activation();

-- Account lifecycle alerts are administrative metadata only; never include email,
-- phone, national ID, or device/IP details in notification content or payload.
CREATE OR REPLACE FUNCTION private.notify_admin_account_status_events()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
DECLARE
  v_actor_id uuid;
  v_audience text;
  v_previous_sub text := current_setting('request.jwt.claim.sub', true);
BEGIN
  IF NEW.tenant_id IS NULL OR NEW.company_id IS NULL THEN RETURN NEW; END IF;
  IF TG_OP = 'INSERT' THEN
    IF NEW.status::text <> 'pending_approval' THEN RETURN NEW; END IF;
  ELSIF OLD.status IS NOT DISTINCT FROM NEW.status
    AND OLD.company_id IS NOT DISTINCT FROM NEW.company_id
    AND OLD.tenant_id IS NOT DISTINCT FROM NEW.tenant_id THEN
    RETURN NEW;
  ELSIF NEW.status::text NOT IN ('pending_approval','suspended','frozen','archived') THEN
    RETURN NEW;
  END IF;

  SELECT ur.user_id INTO v_actor_id
  FROM public.user_roles ur
  WHERE ur.tenant_id = NEW.tenant_id
    AND ur.role IN ('owner','manager')
    AND (ur.company_id = NEW.company_id OR (ur.role = 'owner' AND ur.company_id IS NULL))
  ORDER BY CASE WHEN ur.role = 'owner' THEN 0 ELSE 1 END, ur.created_at
  LIMIT 1;
  IF v_actor_id IS NULL THEN RETURN NEW; END IF;

  v_audience := 'manager';
  BEGIN
    PERFORM set_config('request.jwt.claim.sub', v_actor_id::text, true);
    INSERT INTO public.notifications (
      tenant_id, company_id, audience_type, kind, urgency,
      title, body, payload, action_path, action_label, created_by
    )
    VALUES (
      NEW.tenant_id, NEW.company_id, v_audience, 'admin_account_status_changed', 'urgent',
      'تغيرت حالة حساب مستخدم',
      'تغيرت حالة حساب أحد المستخدمين إلى ' || NEW.status::text || '.',
      jsonb_build_object('profile_id', NEW.id, 'status', NEW.status::text,
                         'event_at', NEW.updated_at),
      '/users', 'إدارة المستخدمين', v_actor_id
    )
    ON CONFLICT DO NOTHING;
    PERFORM set_config('request.jwt.claim.sub', COALESCE(v_previous_sub, ''), true);
  EXCEPTION WHEN OTHERS THEN
    PERFORM set_config('request.jwt.claim.sub', COALESCE(v_previous_sub, ''), true);
    RAISE WARNING 'Account status notification skipped for profile %: %', NEW.id, SQLERRM;
  END;
  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION private.notify_admin_account_status_events() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS trg_notify_admin_account_status_events ON public.profiles;
CREATE TRIGGER trg_notify_admin_account_status_events
AFTER INSERT OR UPDATE OF status, company_id, tenant_id ON public.profiles
FOR EACH ROW EXECUTE FUNCTION private.notify_admin_account_status_events();


-- Serialize delayed-order scans per order and re-check after acquiring the
-- transaction lock. This prevents duplicate alerts from overlapping cron runs
-- without adding a queue/table or changing the kitchen workflow.
CREATE OR REPLACE FUNCTION private.emit_overdue_kitchen_order_notifications()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
DECLARE
  v_order record;
  v_actor_id uuid;
  v_previous_sub text := current_setting('request.jwt.claim.sub', true);
  v_created integer := 0;
BEGIN
  FOR v_order IN
    SELECT ko.id, ko.tenant_id, ko.branch_id, ko.sale_id, ko.status,
           ko.created_at, b.company_id, s.invoice_no
    FROM public.kitchen_orders ko
    JOIN public.branches b
      ON b.id = ko.branch_id
     AND b.tenant_id = ko.tenant_id
    LEFT JOIN public.sales s
      ON s.id = ko.sale_id
     AND s.tenant_id = ko.tenant_id
    WHERE ko.created_at <= now() - interval '30 minutes'
      AND b.company_id IS NOT NULL
      AND NOT EXISTS (
        SELECT 1
        FROM public.kitchen_order_events e
        WHERE e.kitchen_order_id = ko.id
          AND e.new_status IN ('ready', 'cancelled')
          AND e.created_at <= ko.created_at + interval '30 minutes'
      )
      AND NOT EXISTS (
        SELECT 1
        FROM public.notifications n
        WHERE n.tenant_id = ko.tenant_id
          AND n.kind = 'kitchen_order_delayed'
          AND n.payload ->> 'kitchen_order_id' = ko.id::text
      )
    ORDER BY ko.created_at
    LIMIT 500
    FOR UPDATE OF ko SKIP LOCKED
  LOOP
    -- Transaction-scoped lock also protects against concurrent scheduler
    -- invocations that selected the same candidate before either insert.
    PERFORM pg_advisory_xact_lock(hashtextextended(v_order.id::text, 0));

    IF EXISTS (
      SELECT 1 FROM public.notifications n
      WHERE n.tenant_id = v_order.tenant_id
        AND n.kind = 'kitchen_order_delayed'
        AND n.payload ->> 'kitchen_order_id' = v_order.id::text
    ) THEN
      CONTINUE;
    END IF;

    SELECT ur.user_id INTO v_actor_id
    FROM public.user_roles ur
    WHERE ur.tenant_id = v_order.tenant_id
      AND ur.role IN ('owner','manager')
      AND (ur.company_id = v_order.company_id OR (ur.role = 'owner' AND ur.company_id IS NULL))
    ORDER BY CASE WHEN ur.company_id = v_order.company_id THEN 0 ELSE 1 END,
             ur.created_at
    LIMIT 1;

    IF v_actor_id IS NULL THEN
      CONTINUE;
    END IF;

    BEGIN
      PERFORM set_config('request.jwt.claim.sub', v_actor_id::text, true);
      INSERT INTO public.notifications (
        tenant_id, company_id, audience_type, audience_id,
        kind, urgency, title, body, payload, action_path, action_label, created_by
      )
      VALUES (
        v_order.tenant_id, v_order.company_id, 'branch', v_order.branch_id,
        'kitchen_order_delayed', 'urgent',
        'تنبيه تأخر تجهيز الطلب',
        'الطلب رقم ' || COALESCE(v_order.invoice_no::text, '—') ||
          ' لم يصبح جاهزاً خلال 30 دقيقة من إنشائه.',
        jsonb_build_object(
          'kitchen_order_id', v_order.id,
          'sale_id', v_order.sale_id,
          'branch_id', v_order.branch_id,
          'status', v_order.status,
          'created_at', v_order.created_at,
          'delay_minutes', 30
        ),
        '/kitchen', 'فتح شاشة المطبخ', v_actor_id
      );
      IF FOUND THEN
        v_created := v_created + 1;
      END IF;
      PERFORM set_config('request.jwt.claim.sub', COALESCE(v_previous_sub, ''), true);
    EXCEPTION WHEN OTHERS THEN
      PERFORM set_config('request.jwt.claim.sub', COALESCE(v_previous_sub, ''), true);
      RAISE WARNING 'Delayed kitchen notification skipped for order %: %', v_order.id, SQLERRM;
      -- Leave the order eligible; the next scheduled scan retries it.
    END;
  END LOOP;

  PERFORM set_config('request.jwt.claim.sub', COALESCE(v_previous_sub, ''), true);
  RETURN v_created;
EXCEPTION WHEN OTHERS THEN
  PERFORM set_config('request.jwt.claim.sub', COALESCE(v_previous_sub, ''), true);
  RAISE;
END;
$function$;

REVOKE ALL ON FUNCTION private.emit_overdue_kitchen_order_notifications()
  FROM PUBLIC, anon, authenticated;

COMMIT;

-- END MIGRATION: 20261127040400_notification_scope_archive_and_missing_sources.sql

-- =====================================================================
-- SOURCE MIGRATION: 20261127040500_notification_kitchen_ready_actor_safety.sql
-- =====================================================================

-- Reconcile the pre-existing kitchen-ready notification trigger with the
-- company-scoped notification actor guard. Delivery is best-effort and never
-- rolls back a successful kitchen status transition.
BEGIN;

CREATE OR REPLACE FUNCTION private.notify_branch_when_kitchen_ready()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
DECLARE
  v_company_id uuid;
  v_invoice_no integer;
  v_actor_id uuid;
  v_previous_sub text := current_setting('request.jwt.claim.sub', true);
BEGIN
  IF NEW.status = 'ready' AND OLD.status IS DISTINCT FROM NEW.status THEN
    SELECT company_id INTO v_company_id
    FROM public.branches
    WHERE id = NEW.branch_id
      AND tenant_id = NEW.tenant_id;

    IF v_company_id IS NULL THEN
      RETURN NEW;
    END IF;

    SELECT ur.user_id
      INTO v_actor_id
    FROM public.user_roles ur
    WHERE ur.tenant_id = NEW.tenant_id
      AND ur.role IN ('owner', 'manager')
      AND (
        ur.company_id = v_company_id
        OR (ur.role = 'owner' AND ur.company_id IS NULL)
      )
    ORDER BY CASE WHEN ur.company_id = v_company_id THEN 0 ELSE 1 END,
             ur.created_at
    LIMIT 1;

    IF v_actor_id IS NULL THEN
      RETURN NEW;
    END IF;

    SELECT invoice_no INTO v_invoice_no
    FROM public.sales
    WHERE id = NEW.sale_id
      AND tenant_id = NEW.tenant_id;

    BEGIN
      PERFORM set_config('request.jwt.claim.sub', v_actor_id::text, true);

      INSERT INTO public.notifications (
        tenant_id, company_id, audience_type, audience_id, kind, urgency,
        title, body, payload, action_path, action_label, created_by
      )
      VALUES (
        NEW.tenant_id, v_company_id, 'branch', NEW.branch_id,
        'kitchen_order_ready', 'normal',
        'الطلب جاهز للاستلام',
        'الطلب رقم ' || COALESCE(v_invoice_no::text, '—') || ' أصبح جاهزاً.',
        jsonb_build_object(
          'sale_id', NEW.sale_id,
          'kitchen_order_id', NEW.id,
          'invoice_no', v_invoice_no
        ),
        '/kitchen', 'فتح شاشة المطبخ', v_actor_id
      );

      PERFORM set_config('request.jwt.claim.sub', COALESCE(v_previous_sub, ''), true);
    EXCEPTION WHEN OTHERS THEN
      PERFORM set_config('request.jwt.claim.sub', COALESCE(v_previous_sub, ''), true);
      RAISE WARNING 'Kitchen-ready notification was skipped for order %: %', NEW.id, SQLERRM;
    END;
  END IF;

  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION private.notify_branch_when_kitchen_ready()
  FROM PUBLIC, anon, authenticated;

COMMIT;

-- END MIGRATION: 20261127040500_notification_kitchen_ready_actor_safety.sql


-- =====================================================================
-- SOURCE MIGRATION: 20261127050000_redact_customer_notification_payloads.sql
-- =====================================================================

-- Redact customer and financial details from notification payloads.
-- The protected invoice page remains the only place for transaction details.
BEGIN;

CREATE OR REPLACE FUNCTION private.notify_on_customer_credit_invoice()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
DECLARE
  v_company_id uuid;
  v_actor_id uuid;
  v_previous_sub text := current_setting('request.jwt.claim.sub', true);
BEGIN
  IF NEW.status <> 'completed'
     OR NEW.customer_id IS NULL
     OR NEW.payment_method NOT IN ('credit', 'mixed') THEN
    RETURN NEW;
  END IF;

  SELECT b.company_id
    INTO v_company_id
  FROM public.branches b
  WHERE b.id = NEW.branch_id
    AND b.tenant_id = NEW.tenant_id;

  IF v_company_id IS NULL THEN
    RETURN NEW;
  END IF;

  SELECT ur.user_id
    INTO v_actor_id
  FROM public.user_roles ur
  WHERE ur.tenant_id = NEW.tenant_id
    AND ur.role IN ('owner', 'manager')
    AND (
      ur.company_id = v_company_id
      OR (ur.role = 'owner' AND ur.company_id IS NULL)
    )
  ORDER BY CASE WHEN ur.company_id = v_company_id THEN 0 ELSE 1 END,
           ur.created_at
  LIMIT 1;

  IF v_actor_id IS NULL THEN
    RETURN NEW;
  END IF;

  -- The existing notification company-scope trigger requires an owner/manager actor.
  PERFORM set_config('request.jwt.claim.sub', v_actor_id::text, true);

  INSERT INTO public.notifications (
    tenant_id, company_id, audience_type, kind, urgency,
    title, body, payload, action_path, action_label, created_by
  )
  VALUES
  (
    NEW.tenant_id, v_company_id, 'owner', 'customer_credit_invoice_issued', 'urgent',
    'فاتورة عميل آجلة أو جزئية',
    'تم إصدار الفاتورة رقم ' || NEW.invoice_no::text ||
      ' للعميل مع وجود رصيد مستحق.',
    jsonb_build_object(
      'invoice_no', NEW.invoice_no,
      'branch_id', NEW.branch_id,
      'event_type', 'customer_credit_invoice_issued'
    ),
    '/sales/' || NEW.id::text,
    'عرض الفاتورة',
    v_actor_id
  ),
  (
    NEW.tenant_id, v_company_id, 'manager', 'customer_credit_invoice_issued', 'urgent',
    'فاتورة عميل آجلة أو جزئية',
    'تم إصدار الفاتورة رقم ' || NEW.invoice_no::text ||
      ' للعميل مع وجود رصيد مستحق.',
    jsonb_build_object(
      'invoice_no', NEW.invoice_no,
      'branch_id', NEW.branch_id,
      'event_type', 'customer_credit_invoice_issued'
    ),
    '/sales/' || NEW.id::text,
    'عرض الفاتورة',
    v_actor_id
  );

  PERFORM set_config('request.jwt.claim.sub', COALESCE(v_previous_sub, ''), true);
  RETURN NEW;
EXCEPTION WHEN OTHERS THEN
  PERFORM set_config('request.jwt.claim.sub', COALESCE(v_previous_sub, ''), true);
  RAISE WARNING 'Customer invoice notification was skipped for sale/payment event: %', SQLERRM;
  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION private.notify_on_customer_credit_invoice() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.notify_on_customer_invoice_collection()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
DECLARE
  v_sale record;
  v_actor_id uuid;
  v_paid numeric(14,2);
  v_refunded numeric(14,2);
  v_remaining numeric(14,2);
  v_previous_sub text := current_setting('request.jwt.claim.sub', true);
  v_kind text;
  v_title text;
  v_body text;
BEGIN
  SELECT s.id, s.tenant_id, s.branch_id, s.invoice_no, s.total,
         b.company_id
    INTO v_sale
  FROM public.sales s
  JOIN public.branches b
    ON b.id = s.branch_id
   AND b.tenant_id = s.tenant_id
  WHERE s.id = NEW.sale_id
    AND s.tenant_id = NEW.tenant_id
    AND s.customer_id = NEW.customer_id
    AND s.status = 'completed';

  IF NOT FOUND OR v_sale.company_id IS NULL THEN
    RETURN NEW;
  END IF;

  SELECT
    COALESCE((SELECT sum(p.amount) FROM public.payments p
              WHERE p.sale_id = v_sale.id AND p.tenant_id = v_sale.tenant_id), 0)
    + COALESCE((SELECT sum(cp.amount) FROM public.customer_payments cp
                WHERE cp.sale_id = v_sale.id AND cp.tenant_id = v_sale.tenant_id), 0)
    INTO v_paid;

  SELECT COALESCE(sum(r.total), 0)
    INTO v_refunded
  FROM public.sale_refunds r
  WHERE r.sale_id = v_sale.id
    AND r.tenant_id = v_sale.tenant_id;

  v_remaining := greatest(round(v_sale.total - v_paid - v_refunded, 2), 0);

  SELECT ur.user_id
    INTO v_actor_id
  FROM public.user_roles ur
  WHERE ur.tenant_id = v_sale.tenant_id
    AND ur.role IN ('owner', 'manager')
    AND (
      ur.company_id = v_sale.company_id
      OR (ur.role = 'owner' AND ur.company_id IS NULL)
    )
  ORDER BY CASE WHEN ur.company_id = v_sale.company_id THEN 0 ELSE 1 END,
           ur.created_at
  LIMIT 1;

  IF v_actor_id IS NULL THEN
    RETURN NEW;
  END IF;

  IF v_remaining <= 0 THEN
    v_kind := 'customer_invoice_balance_cleared';
    v_title := 'تم إغلاق رصيد الفاتورة';
    v_body := 'اكتمل تسوية رصيد الفاتورة رقم ' || v_sale.invoice_no::text || '.';
  ELSE
    v_kind := 'customer_invoice_payment_received';
    v_title := 'تم استلام دفعة على فاتورة';
    v_body := 'تم استلام دفعة على الفاتورة رقم ' ||
      v_sale.invoice_no::text || '. راجع شاشة الفاتورة المصرح بها للتفاصيل.';
  END IF;

  PERFORM set_config('request.jwt.claim.sub', v_actor_id::text, true);

  INSERT INTO public.notifications (
    tenant_id, company_id, audience_type, kind, urgency,
    title, body, payload, action_path, action_label, created_by
  )
  VALUES
  (
    v_sale.tenant_id, v_sale.company_id, 'owner', v_kind, 'normal',
    v_title, v_body,
    jsonb_build_object(
      'invoice_no', v_sale.invoice_no,
      'branch_id', v_sale.branch_id,
      'event_type', v_kind
    ),
    '/sales/' || v_sale.id::text,
    'عرض الفاتورة',
    v_actor_id
  ),
  (
    v_sale.tenant_id, v_sale.company_id, 'manager', v_kind, 'normal',
    v_title, v_body,
    jsonb_build_object(
      'invoice_no', v_sale.invoice_no,
      'branch_id', v_sale.branch_id,
      'event_type', v_kind
    ),
    '/sales/' || v_sale.id::text,
    'عرض الفاتورة',
    v_actor_id
  );

  PERFORM set_config('request.jwt.claim.sub', COALESCE(v_previous_sub, ''), true);
  RETURN NEW;
EXCEPTION WHEN OTHERS THEN
  PERFORM set_config('request.jwt.claim.sub', COALESCE(v_previous_sub, ''), true);
  RAISE WARNING 'Customer invoice notification was skipped for sale/payment event: %', SQLERRM;
  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION private.notify_on_customer_invoice_collection() FROM PUBLIC, anon, authenticated;

COMMIT;

-- END MIGRATION: 20261127050000_redact_customer_notification_payloads.sql


-- SOURCE MIGRATION: 20261128000100_harden_expense_payroll_table_grants.sql
-- Financial and payroll records must not be directly deleted or truncated by API roles.
-- Preserve the existing authenticated read/insert/update workflows; destructive
-- operations remain available only through explicitly authorized server RPCs.
BEGIN;

REVOKE ALL PRIVILEGES ON TABLE
  public.expenses,
  public.payroll_runs,
  public.payroll_items
FROM PUBLIC, anon;

REVOKE DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE
  public.expenses,
  public.payroll_runs,
  public.payroll_items
FROM PUBLIC, authenticated;

GRANT SELECT, INSERT, UPDATE ON TABLE
  public.expenses,
  public.payroll_runs,
  public.payroll_items
TO authenticated;

-- Payroll runs/items must not have a permissive DELETE policy. Replace the former
-- FOR ALL policies with explicit INSERT and UPDATE policies; server-only rollback
-- and rejection RPCs continue to use their privileged execution path.
DROP POLICY IF EXISTS payroll_runs_write ON public.payroll_runs;
DROP POLICY IF EXISTS payroll_items_write ON public.payroll_items;
DROP POLICY IF EXISTS permission_scope_payroll_runs_delete ON public.payroll_runs;
DROP POLICY IF EXISTS permission_scope_payroll_items_delete ON public.payroll_items;

CREATE POLICY payroll_runs_insert_access
ON public.payroll_runs
FOR INSERT
TO authenticated
WITH CHECK (
  private.is_super_owner((SELECT auth.uid() AS uid))
  OR private.user_has_role_in_tenant((SELECT auth.uid() AS uid), tenant_id, ARRAY['owner'::text])
  OR (
    private.user_has_role_in_tenant((SELECT auth.uid() AS uid), tenant_id, ARRAY['manager'::text])
    AND (
      branch_id IS NULL
      OR branch_id IN (
        SELECT profiles.branch_id
        FROM public.profiles
        WHERE profiles.id = (SELECT auth.uid() AS uid)
      )
    )
  )
);

CREATE POLICY payroll_runs_update_access
ON public.payroll_runs
FOR UPDATE
TO authenticated
USING (
  private.is_super_owner((SELECT auth.uid() AS uid))
  OR private.user_has_role_in_tenant((SELECT auth.uid() AS uid), tenant_id, ARRAY['owner'::text])
  OR (
    private.user_has_role_in_tenant((SELECT auth.uid() AS uid), tenant_id, ARRAY['manager'::text])
    AND (
      branch_id IS NULL
      OR branch_id IN (
        SELECT profiles.branch_id
        FROM public.profiles
        WHERE profiles.id = (SELECT auth.uid() AS uid)
      )
    )
  )
)
WITH CHECK (
  private.is_super_owner((SELECT auth.uid() AS uid))
  OR private.user_has_role_in_tenant((SELECT auth.uid() AS uid), tenant_id, ARRAY['owner'::text])
  OR (
    private.user_has_role_in_tenant((SELECT auth.uid() AS uid), tenant_id, ARRAY['manager'::text])
    AND (
      branch_id IS NULL
      OR branch_id IN (
        SELECT profiles.branch_id
        FROM public.profiles
        WHERE profiles.id = (SELECT auth.uid() AS uid)
      )
    )
  )
);

CREATE POLICY payroll_items_insert_access
ON public.payroll_items
FOR INSERT
TO authenticated
WITH CHECK (
  private.is_super_owner((SELECT auth.uid() AS uid))
  OR private.user_has_role_in_tenant((SELECT auth.uid() AS uid), tenant_id, ARRAY['owner'::text, 'manager'::text])
);

CREATE POLICY payroll_items_update_access
ON public.payroll_items
FOR UPDATE
TO authenticated
USING (
  private.is_super_owner((SELECT auth.uid() AS uid))
  OR private.user_has_role_in_tenant((SELECT auth.uid() AS uid), tenant_id, ARRAY['owner'::text, 'manager'::text])
)
WITH CHECK (
  private.is_super_owner((SELECT auth.uid() AS uid))
  OR private.user_has_role_in_tenant((SELECT auth.uid() AS uid), tenant_id, ARRAY['owner'::text, 'manager'::text])
);

COMMIT;

-- END MIGRATION: 20261128000100_harden_expense_payroll_table_grants.sql


-- SOURCE MIGRATION: 20261128000200_harden_public_api_role_grants.sql
-- Align the hosted migration role's default privileges with the least-privilege
-- defaults already established for postgres. RLS is not a substitute for removing
-- API-role TRUNCATE/REFERENCES/TRIGGER grants, because those are not row policies.
BEGIN;

-- No unauthenticated Data API access is intended for this authenticated business app.
REVOKE ALL PRIVILEGES ON ALL TABLES IN SCHEMA public FROM anon;
REVOKE ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public FROM anon;

-- Keep authenticated DML permissions and RLS policies intact, but remove DDL-like
-- privileges that are not needed by the client and are not protected by RLS.
REVOKE TRUNCATE, REFERENCES, TRIGGER
ON ALL TABLES IN SCHEMA public
FROM authenticated;

-- This is a trigger-only function. Its existing trigger remains functional without
-- allowing direct API-role invocation.
REVOKE EXECUTE ON FUNCTION public.prevent_tenant_owner_id_change()
FROM PUBLIC, anon;

-- Hosted migrations may create objects as supabase_admin rather than postgres.
-- Apply the same least-privilege defaults to that creator role so future objects
-- are not automatically exposed to anon/authenticated/service_role.
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'supabase_admin') THEN
    EXECUTE 'ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public REVOKE ALL ON TABLES FROM anon, authenticated, service_role';
    EXECUTE 'ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public REVOKE ALL ON SEQUENCES FROM anon, authenticated, service_role';
    EXECUTE 'ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public REVOKE ALL ON FUNCTIONS FROM anon, authenticated, service_role';
    EXECUTE 'ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC';
  END IF;
END;
$$;

COMMIT;

-- END MIGRATION: 20261128000200_harden_public_api_role_grants.sql

-- SOURCE MIGRATION: 20261130194848_optimize_notification_reads_rls_initplan.sql
-- Policies added after the initial RLS optimization migration must also
-- evaluate the JWT subject once per statement, not once per candidate row.
-- This changes only expression evaluation; the authorization predicates remain
-- byte-for-byte equivalent apart from wrapping auth.uid() in a scalar subquery.
BEGIN;

DO $$
DECLARE
  p record;
  v_using text;
  v_check text;
  v_sql text;
BEGIN
  FOR p IN
    SELECT schemaname, tablename, policyname, qual, with_check
    FROM pg_policies
    WHERE schemaname = 'public'
      AND tablename = 'notification_reads'
      AND (
        COALESCE(qual, '') LIKE '%auth.uid()%'
        OR COALESCE(with_check, '') LIKE '%auth.uid()%'
      )
  LOOP
    v_using := CASE
      WHEN p.qual IS NULL THEN NULL
      ELSE replace(p.qual, 'auth.uid()', '(SELECT auth.uid())')
    END;
    v_check := CASE
      WHEN p.with_check IS NULL THEN NULL
      ELSE replace(p.with_check, 'auth.uid()', '(SELECT auth.uid())')
    END;

    v_sql := format('ALTER POLICY %I ON %I.%I', p.policyname, p.schemaname, p.tablename);
    IF v_using IS NOT NULL THEN
      v_sql := v_sql || format(' USING (%s)', v_using);
    END IF;
    IF v_check IS NOT NULL THEN
      v_sql := v_sql || format(' WITH CHECK (%s)', v_check);
    END IF;
    EXECUTE v_sql;
  END LOOP;
END;
$$;

COMMIT;

-- END MIGRATION: 20261130194848_optimize_notification_reads_rls_initplan.sql

-- SOURCE MIGRATION: 20261130203911_permission_override_target_role_security_gates.sql
-- Direct Data API writes to permission overrides must enforce the same
-- authority checks as the validated setUserPermission server action.
-- These restrictive policies are ANDed with existing role/tenant policies.
BEGIN;

CREATE OR REPLACE FUNCTION private.can_manage_permission_override_target(
  _tenant_id uuid,
  _target_user_id uuid
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
  SELECT
    (select auth.uid()) IS NOT NULL
    AND _tenant_id IS NOT NULL
    AND _target_user_id IS NOT NULL
    AND _target_user_id <> (select auth.uid())
    AND NOT private.is_super_owner_target((select auth.uid()), _target_user_id)
    AND EXISTS (
      SELECT 1
      FROM public.user_roles target_role
      WHERE target_role.user_id = _target_user_id
        AND target_role.tenant_id = _tenant_id
    )
    AND (
      public.is_super_owner((select auth.uid()))
      OR (
        -- A tenant-wide owner is the only tenant role that may manage
        -- managers or users outside a specific company/branch.
        EXISTS (
          SELECT 1
          FROM public.user_roles actor_role
          WHERE actor_role.user_id = (select auth.uid())
            AND actor_role.tenant_id = _tenant_id
            AND actor_role.role = 'owner'
            AND actor_role.company_id IS NULL
            AND actor_role.branch_id IS NULL
        )
        OR (
          NOT EXISTS (
            SELECT 1
            FROM public.user_roles protected_target_role
            WHERE protected_target_role.user_id = _target_user_id
              AND protected_target_role.tenant_id = _tenant_id
              AND protected_target_role.role IN ('owner', 'manager')
          )
          -- Every target membership must match one complete actor scope tuple.
          AND NOT EXISTS (
            SELECT 1
            FROM public.user_roles target_role
            WHERE target_role.user_id = _target_user_id
              AND target_role.tenant_id = _tenant_id
              AND NOT EXISTS (
                SELECT 1
                FROM public.user_roles actor_role
                WHERE actor_role.user_id = (select auth.uid())
                  AND actor_role.tenant_id = _tenant_id
                  AND actor_role.role IN ('owner','manager')
                  AND (
                    (
                      actor_role.company_id IS NOT NULL
                      AND target_role.company_id = actor_role.company_id
                      AND (
                        actor_role.branch_id IS NULL
                        OR target_role.branch_id = actor_role.branch_id
                      )
                    )
                    OR (
                      actor_role.company_id IS NULL
                      AND actor_role.branch_id IS NOT NULL
                      AND target_role.branch_id = actor_role.branch_id
                    )
                  )
              )
          )
          -- Managers may manage only the employees they hired.
          AND private.can_access_creator_company(_tenant_id, _target_user_id)
          AND (
            NOT EXISTS (
              SELECT 1
              FROM public.user_roles actor_role
              WHERE actor_role.user_id = (select auth.uid())
                AND actor_role.tenant_id = _tenant_id
                AND actor_role.role = 'manager'
            )
            OR NOT EXISTS (
              SELECT 1
              FROM public.user_roles target_role
              WHERE target_role.user_id = _target_user_id
                AND target_role.tenant_id = _tenant_id
                AND target_role.hired_by IS DISTINCT FROM (select auth.uid())
            )
          )
        )
      )
    );
$function$;

REVOKE ALL ON FUNCTION private.can_manage_permission_override_target(uuid,uuid)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.can_manage_permission_override_target(uuid,uuid)
  TO authenticated, service_role;

-- Replace the earlier company-only UPO boundary with a complete
-- company+branch membership-tuple check. This remains restrictive.
DROP POLICY IF EXISTS company_scope_user_permission_overrides_insert
  ON public.user_permission_overrides;
CREATE POLICY company_scope_user_permission_overrides_insert
ON public.user_permission_overrides
AS RESTRICTIVE FOR INSERT TO authenticated
WITH CHECK (
  private.can_manage_permission_override_target(tenant_id, user_id)
);

DROP POLICY IF EXISTS company_scope_user_permission_overrides_update
  ON public.user_permission_overrides;
CREATE POLICY company_scope_user_permission_overrides_update
ON public.user_permission_overrides
AS RESTRICTIVE FOR UPDATE TO authenticated
USING (
  private.can_manage_permission_override_target(tenant_id, user_id)
)
WITH CHECK (
  private.can_manage_permission_override_target(tenant_id, user_id)
);

DROP POLICY IF EXISTS company_scope_user_permission_overrides_delete
  ON public.user_permission_overrides;
CREATE POLICY company_scope_user_permission_overrides_delete
ON public.user_permission_overrides
AS RESTRICTIVE FOR DELETE TO authenticated
USING (
  private.can_manage_permission_override_target(tenant_id, user_id)
);

DROP POLICY IF EXISTS permission_gate_user_permission_overrides_insert
  ON public.user_permission_overrides;
CREATE POLICY permission_gate_user_permission_overrides_insert
ON public.user_permission_overrides
AS RESTRICTIVE FOR INSERT TO authenticated
WITH CHECK (
  granted_by = (select auth.uid())
  AND (
    public.is_super_owner((select auth.uid()))
    OR (
      public.has_permission((select auth.uid()), tenant_id, 'permissions.manage')
      AND public.has_permission((select auth.uid()), tenant_id, permission_key)
    )
  )
);

DROP POLICY IF EXISTS permission_gate_user_permission_overrides_update
  ON public.user_permission_overrides;
CREATE POLICY permission_gate_user_permission_overrides_update
ON public.user_permission_overrides
AS RESTRICTIVE FOR UPDATE TO authenticated
USING (
  public.is_super_owner((select auth.uid()))
  OR (
    public.has_permission((select auth.uid()), tenant_id, 'permissions.manage')
    AND public.has_permission((select auth.uid()), tenant_id, permission_key)
  )
)
WITH CHECK (
  granted_by = (select auth.uid())
  AND (
    public.is_super_owner((select auth.uid()))
    OR (
      public.has_permission((select auth.uid()), tenant_id, 'permissions.manage')
      AND public.has_permission((select auth.uid()), tenant_id, permission_key)
    )
  )
);

DROP POLICY IF EXISTS permission_gate_user_permission_overrides_delete
  ON public.user_permission_overrides;
CREATE POLICY permission_gate_user_permission_overrides_delete
ON public.user_permission_overrides
AS RESTRICTIVE FOR DELETE TO authenticated
USING (
  public.is_super_owner((select auth.uid()))
  OR (
    public.has_permission((select auth.uid()), tenant_id, 'permissions.manage')
    AND public.has_permission((select auth.uid()), tenant_id, permission_key)
  )
);

COMMIT;
-- END MIGRATION: 20261130203911_permission_override_target_role_security_gates.sql

-- SOURCE MIGRATION: 20261130204102_prevent_direct_expense_deletion.sql
-- Financial expense records must not be physically deleted by authenticated clients.
-- A future void/reversal workflow must preserve the source record and audit trail.
BEGIN;

DROP POLICY IF EXISTS "Admins delete expenses" ON public.expenses;
DROP POLICY IF EXISTS permission_gate_expenses_delete ON public.expenses;
DROP POLICY IF EXISTS company_boundary_expenses_delete ON public.expenses;
DROP POLICY IF EXISTS permission_scope_expenses_delete ON public.expenses;
REVOKE DELETE ON TABLE public.expenses FROM PUBLIC, anon, authenticated;

COMMIT;
-- END MIGRATION: 20261130204102_prevent_direct_expense_deletion.sql

-- SOURCE MIGRATION: 20261201010000_harden_purchase_rpc_numeric_and_supplier_validation.sql
-- =====================================================================
-- Preserve the already-private privileged implementations created by the
-- baseline hardening migration. Replace their bodies with the latest permission-
-- checked implementations rather than ALTER ... SET SCHEMA (which collides when
-- the private overload already exists).
BEGIN;

GRANT USAGE ON SCHEMA private TO authenticated, service_role;

CREATE OR REPLACE FUNCTION private.create_purchase_with_items(
  _tenant_id uuid,
  _branch_id uuid,
  _user_id uuid,
  _supplier_id uuid,
  _reference text,
  _notes text,
  _items jsonb
)
RETURNS public.purchases
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $$
DECLARE
  v_item jsonb;
  v_product_id uuid;
  v_quantity numeric(14,3);
  v_cost_price numeric(12,2);
  v_line_total numeric(12,2);
  v_total numeric(12,2) := 0;
  v_purchase public.purchases%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL OR auth.uid() <> _user_id THEN
    RAISE EXCEPTION 'Authenticated purchaser identity mismatch'
      USING ERRCODE = '42501';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM public.branches
    WHERE id = _branch_id
      AND tenant_id = _tenant_id
      AND is_active = true
  ) THEN
    RAISE EXCEPTION 'Purchase branch does not belong to the requested tenant or is inactive'
      USING ERRCODE = '23503';
  END IF;

  IF NOT (
    (
      public.has_permission(auth.uid(), _tenant_id, 'purchases.create')
      OR public.has_permission(auth.uid(), _tenant_id, 'purchases.manage')
    )
    AND private.can_access_branch(auth.uid(), _tenant_id, _branch_id)
  )
  THEN
    RAISE EXCEPTION 'You cannot receive purchases in this branch'
      USING ERRCODE = '42501';
  END IF;

  IF _supplier_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.suppliers
     WHERE id = _supplier_id AND tenant_id = _tenant_id AND is_active = true
  ) THEN
    RAISE EXCEPTION 'Supplier does not belong to the requested tenant or is inactive'
      USING ERRCODE = '23503';
  END IF;

  IF _items IS NULL OR jsonb_typeof(_items) IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'Purchase items must be a JSON array'
      USING ERRCODE = '22023';
  END IF;
  IF jsonb_array_length(_items) = 0 OR jsonb_array_length(_items) > 300 THEN
    RAISE EXCEPTION 'Purchase must contain between 1 and 300 items'
      USING ERRCODE = '22023';
  END IF;

  -- Validate all products and calculate the total server-side.
  FOR v_item IN
    SELECT value FROM jsonb_array_elements(_items)
     ORDER BY (value->>'product_id')::uuid
  LOOP
    v_product_id := (v_item->>'product_id')::uuid;
    v_quantity := (v_item->>'quantity')::numeric;
    v_cost_price := (v_item->>'cost_price')::numeric;

    IF v_quantity IS NULL OR v_quantity = 'NaN'::numeric OR v_quantity <= 0 OR v_quantity > 999999.999
       OR v_cost_price IS NULL OR v_cost_price = 'NaN'::numeric OR v_cost_price < 0
    THEN
      RAISE EXCEPTION 'Invalid purchase quantity or cost price'
        USING ERRCODE = '22023';
    END IF;

    PERFORM 1
      FROM public.products
     WHERE id = v_product_id
       AND tenant_id = _tenant_id
       AND is_active = true
     FOR UPDATE;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Purchase product is unavailable or belongs to another tenant'
        USING ERRCODE = '23503';
    END IF;

    v_line_total := round(v_quantity * v_cost_price, 2);
    v_total := v_total + v_line_total;
  END LOOP;

  INSERT INTO public.purchases (
    tenant_id, branch_id, supplier_id, user_id,
    reference, notes, total, status
  )
  VALUES (
    _tenant_id, _branch_id, _supplier_id, _user_id,
    NULLIF(btrim(_reference), ''), NULLIF(btrim(_notes), ''),
    round(v_total, 2), 'received'
  )
  RETURNING * INTO v_purchase;

  -- Existing purchase-item trigger updates inventory and records the stock
  -- transaction in this same database transaction.
  FOR v_item IN
    SELECT value FROM jsonb_array_elements(_items)
     ORDER BY (value->>'product_id')::uuid
  LOOP
    v_product_id := (v_item->>'product_id')::uuid;
    v_quantity := (v_item->>'quantity')::numeric;
    v_cost_price := (v_item->>'cost_price')::numeric;

    INSERT INTO public.purchase_items (
      tenant_id, purchase_id, product_id, quantity, cost_price, line_total
    )
    VALUES (
      _tenant_id, v_purchase.id, v_product_id, v_quantity, v_cost_price,
      round(v_quantity * v_cost_price, 2)
    );
  END LOOP;

  RETURN v_purchase;
END;
$$;

ALTER FUNCTION private.create_purchase_with_items(uuid, uuid, uuid, uuid, text, text, jsonb)
  SET search_path = pg_catalog, public, private, pg_temp;
REVOKE ALL ON FUNCTION private.create_purchase_with_items(uuid, uuid, uuid, uuid, text, text, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.create_purchase_with_items(uuid, uuid, uuid, uuid, text, text, jsonb) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.create_purchase_with_items(
  _tenant_id uuid, _branch_id uuid, _user_id uuid, _supplier_id uuid,
  _reference text, _notes text, _items jsonb
)
RETURNS public.purchases
LANGUAGE sql
SECURITY INVOKER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
  SELECT private.create_purchase_with_items(
    _tenant_id, _branch_id, _user_id, _supplier_id, _reference, _notes, _items
  );
$function$;
REVOKE ALL ON FUNCTION public.create_purchase_with_items(uuid, uuid, uuid, uuid, text, text, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_purchase_with_items(uuid, uuid, uuid, uuid, text, text, jsonb) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION private.create_purchase_return(
  _tenant_id uuid,
  _purchase_id uuid,
  _reason text,
  _items jsonb
)
RETURNS public.purchase_returns
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $$
DECLARE
  v_purchase public.purchases%ROWTYPE;
  v_line public.purchase_items%ROWTYPE;
  v_item jsonb;
  v_return public.purchase_returns%ROWTYPE;
  v_item_id uuid;
  v_qty numeric(14,3);
  v_prior_qty numeric(14,3);
  v_total numeric(12,2) := 0;
  v_line_total numeric(12,2);
  v_last_product_id uuid;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501'; END IF;
  IF _tenant_id IS NULL OR _purchase_id IS NULL OR _reason IS NULL OR length(btrim(_reason)) NOT BETWEEN 2 AND 500 THEN
    RAISE EXCEPTION 'Invalid supplier return details' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO v_purchase FROM public.purchases WHERE id = _purchase_id AND tenant_id = _tenant_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Purchase not found in this tenant' USING ERRCODE = 'P0002'; END IF;
  IF v_purchase.status <> 'received' THEN RAISE EXCEPTION 'Only received purchases can be returned' USING ERRCODE = '55000'; END IF;
  IF NOT (
    (
      public.has_permission(auth.uid(), _tenant_id, 'purchases.returns.create')
      OR public.has_permission(auth.uid(), _tenant_id, 'purchases.manage')
    )
    AND private.can_access_branch(auth.uid(), _tenant_id, v_purchase.branch_id)
  ) THEN RAISE EXCEPTION 'You cannot return purchases from this branch' USING ERRCODE = '42501'; END IF;
  IF _items IS NULL OR jsonb_typeof(_items) <> 'array' OR jsonb_array_length(_items) = 0 OR jsonb_array_length(_items) > 300 THEN
    RAISE EXCEPTION 'Return must contain between 1 and 300 items' USING ERRCODE = '22023';
  END IF;
  IF (SELECT count(*) FROM jsonb_array_elements(_items))
     <> (SELECT count(DISTINCT value->>'purchase_item_id') FROM jsonb_array_elements(_items)) THEN
    RAISE EXCEPTION 'A purchase item may appear only once in a return request' USING ERRCODE = '22023';
  END IF;

  FOR v_item IN SELECT value FROM jsonb_array_elements(_items) ORDER BY (value->>'purchase_item_id')::uuid LOOP
    v_item_id := (v_item->>'purchase_item_id')::uuid;
    v_qty := (v_item->>'quantity')::numeric;
    IF v_item_id IS NULL OR v_qty IS NULL OR v_qty = 'NaN'::numeric OR v_qty <= 0 OR v_qty > 999999.999 THEN
      RAISE EXCEPTION 'Invalid purchase return item or quantity' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO v_line FROM public.purchase_items
    WHERE id = v_item_id AND purchase_id = _purchase_id AND tenant_id = _tenant_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Return item does not belong to this purchase' USING ERRCODE = '23503'; END IF;
    SELECT COALESCE(sum(ri.quantity),0) INTO v_prior_qty
    FROM public.purchase_return_items ri
    JOIN public.purchase_returns r ON r.id = ri.purchase_return_id
    WHERE ri.purchase_item_id = v_item_id AND r.purchase_id = _purchase_id;
    IF v_prior_qty + v_qty > v_line.quantity THEN
      RAISE EXCEPTION 'Return quantity exceeds the remaining purchased quantity for %', v_line.id USING ERRCODE = '23514';
    END IF;
    v_total := v_total + round(v_line.cost_price * v_qty, 2);
  END LOOP;

  INSERT INTO public.purchase_returns (tenant_id, purchase_id, branch_id, processed_by, total, reason)
  VALUES (_tenant_id, _purchase_id, v_purchase.branch_id, auth.uid(), round(v_total,2), btrim(_reason))
  RETURNING * INTO v_return;

  FOR v_item IN SELECT value FROM jsonb_array_elements(_items) ORDER BY (value->>'purchase_item_id')::uuid LOOP
    v_item_id := (v_item->>'purchase_item_id')::uuid;
    v_qty := (v_item->>'quantity')::numeric;
    SELECT * INTO v_line FROM public.purchase_items WHERE id = v_item_id AND purchase_id = _purchase_id AND tenant_id = _tenant_id;
    v_line_total := round(v_line.cost_price * v_qty, 2);

    INSERT INTO public.purchase_return_items (
      tenant_id, purchase_return_id, purchase_item_id, product_id,
      product_name, quantity, cost_price, line_total
    ) VALUES (
      _tenant_id, v_return.id, v_line.id, v_line.product_id,
      COALESCE((SELECT p.name FROM public.products p WHERE p.id=v_line.product_id), 'منتج محذوف'),
      v_qty, v_line.cost_price, v_line_total
    );

    PERFORM public.apply_stock_change(_tenant_id, v_line.product_id, v_purchase.branch_id, -v_qty);
    INSERT INTO public.inventory_transactions (
      tenant_id, product_id, branch_id, user_id, txn_type, quantity,
      reference_type, reference_id, reason
    ) VALUES (
      _tenant_id, v_line.product_id, v_purchase.branch_id, auth.uid(), 'out', -v_qty,
      'purchase_return', v_return.id, 'إرجاع بضاعة إلى المورد'
    );
  END LOOP;
  RETURN v_return;
END;
$$;

ALTER FUNCTION private.create_purchase_return(uuid, uuid, text, jsonb)
  SET search_path = pg_catalog, public, private, pg_temp;
REVOKE ALL ON FUNCTION private.create_purchase_return(uuid, uuid, text, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.create_purchase_return(uuid, uuid, text, jsonb) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.create_purchase_return(
  _tenant_id uuid, _purchase_id uuid, _reason text, _items jsonb
)
RETURNS public.purchase_returns
LANGUAGE sql
SECURITY INVOKER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
  SELECT private.create_purchase_return(_tenant_id, _purchase_id, _reason, _items);
$function$;
REVOKE ALL ON FUNCTION public.create_purchase_return(uuid, uuid, text, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_purchase_return(uuid, uuid, text, jsonb) TO authenticated, service_role;

COMMIT;

-- END MIGRATION: 20261201010000_harden_purchase_rpc_numeric_and_supplier_validation.sql



-- =====================================================================
-- SOURCE MIGRATION: 20261201020000_allow_payroll_rerun_after_rejection.sql
-- =====================================================================

-- Preserve rejected payroll runs as audit history while allowing a corrected
-- run for the same tenant/branch/period. The partial unique indexes keep active
-- runs idempotent under concurrent requests.
BEGIN;

ALTER TABLE public.payroll_runs
  DROP CONSTRAINT IF EXISTS payroll_runs_tenant_id_branch_id_period_year_period_month_key;

DROP INDEX IF EXISTS public.uq_payroll_runs_tenant_branch_period;
DROP INDEX IF EXISTS public.uq_payroll_runs_tenant_unbranched_period;

CREATE UNIQUE INDEX uq_payroll_runs_tenant_branch_period
  ON public.payroll_runs (tenant_id, branch_id, period_year, period_month)
  WHERE branch_id IS NOT NULL AND status <> 'rejected';

CREATE UNIQUE INDEX uq_payroll_runs_tenant_unbranched_period
  ON public.payroll_runs (tenant_id, period_year, period_month)
  WHERE branch_id IS NULL AND status <> 'rejected';

COMMIT;


-- END MIGRATION: 20261201020000_allow_payroll_rerun_after_rejection.sql



-- =====================================================================
-- SOURCE MIGRATION: 20261201030000_atomic_payroll_generation.sql
-- Generate a payroll run, its items, and bonus/deduction links in one transaction.
-- The authenticated actor and company/branch scope are revalidated in the database.
BEGIN;

-- Align manual attendance choices with the persisted model and payroll inputs.
ALTER TABLE public.attendance
  DROP CONSTRAINT IF EXISTS attendance_status_check;
ALTER TABLE public.attendance
  ADD CONSTRAINT attendance_status_check CHECK (
    status = ANY (ARRAY[
      'present','late','early_leave','overtime','absent','absent_excused',
      'absent_unexcused','weekly_holiday','official_holiday','annual_leave',
      'sick_leave','mission','training','suspended','leave','holiday','half_day'
    ]::text[])
  ) NOT VALID;
ALTER TABLE public.attendance
  VALIDATE CONSTRAINT attendance_status_check;

ALTER TABLE public.attendance
  DROP CONSTRAINT IF EXISTS attendance_payroll_inputs_nonnegative_check;
ALTER TABLE public.attendance
  ADD CONSTRAINT attendance_payroll_inputs_nonnegative_check CHECK (
    COALESCE(hours_worked, 0) >= 0
    AND COALESCE(late_minutes, 0) >= 0
    AND COALESCE(early_leave_minutes, 0) >= 0
    AND COALESCE(overtime_hours, 0) >= 0
    AND COALESCE(hours_worked::text, '0') NOT IN ('NaN', 'Infinity', '-Infinity')
    AND COALESCE(late_minutes::text, '0') NOT IN ('NaN', 'Infinity', '-Infinity')
    AND COALESCE(early_leave_minutes::text, '0') NOT IN ('NaN', 'Infinity', '-Infinity')
    AND COALESCE(overtime_hours::text, '0') NOT IN ('NaN', 'Infinity', '-Infinity')
  ) NOT VALID;
ALTER TABLE public.attendance
  VALIDATE CONSTRAINT attendance_payroll_inputs_nonnegative_check;

ALTER TABLE public.payroll_items
  ADD COLUMN IF NOT EXISTS bonus_details jsonb NOT NULL DEFAULT '[]'::jsonb,
  ADD COLUMN IF NOT EXISTS deduction_details jsonb NOT NULL DEFAULT '[]'::jsonb;

DO $constraints$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.payroll_items'::regclass AND conname='payroll_items_bonus_details_array_check') THEN
    ALTER TABLE public.payroll_items ADD CONSTRAINT payroll_items_bonus_details_array_check CHECK (jsonb_typeof(bonus_details)='array') NOT VALID;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.payroll_items'::regclass AND conname='payroll_items_deduction_details_array_check') THEN
    ALTER TABLE public.payroll_items ADD CONSTRAINT payroll_items_deduction_details_array_check CHECK (jsonb_typeof(deduction_details)='array') NOT VALID;
  END IF;
END;
$constraints$;

ALTER TABLE public.payroll_items VALIDATE CONSTRAINT payroll_items_bonus_details_array_check;
ALTER TABLE public.payroll_items VALIDATE CONSTRAINT payroll_items_deduction_details_array_check;

CREATE OR REPLACE FUNCTION private.run_monthly_payroll(
  _tenant_id uuid,
  _branch_id uuid,
  _month integer,
  _year integer
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
DECLARE
  v_actor_id uuid := auth.uid();
  v_actor_company_id uuid;
  v_branch_company_id uuid;
  v_is_super_owner boolean := false;
  v_is_tenant_owner boolean := false;
  v_start_date date;
  v_end_date date;
  v_run_id uuid;
  v_employee record;
  v_bonus record;
  v_deduction record;
  v_attendance record;
  v_existing_created_by uuid;
  v_existing_run_id uuid;
  v_existing_total_gross numeric;
  v_existing_total_net numeric;
  v_existing_total_bonuses numeric;
  v_existing_total_deductions numeric;
  v_existing_invalid_items integer;
  v_bonus_details jsonb;
  v_deduction_details jsonb;
  v_item_id uuid;
  v_bonus_ids uuid[];
  v_deduction_ids uuid[];
  v_bonus_total numeric;
  v_manual_deductions numeric;
  v_present_days numeric;
  v_half_day_absent numeric;
  v_paid_leave_days numeric;
  v_leave_is_paid boolean;
  v_holidays integer;
  v_leave_days integer;
  v_unexcused_absent integer;
  v_total_late_minutes numeric;
  v_total_early_leave_minutes numeric;
  v_overtime_hours numeric;
  v_worked_hours numeric;
  v_working_days numeric;
  v_working_hours_per_day numeric;
  v_base_monthly numeric;
  v_daily_rate numeric;
  v_hourly_rate numeric;
  v_salary_type text;
  v_overtime_amount numeric;
  v_base_earnings numeric;
  v_absence_deduction numeric;
  v_late_deduction numeric;
  v_deductions_total numeric;
  v_gross numeric;
  v_net numeric;
  v_total_gross numeric := 0;
  v_total_net numeric := 0;
  v_total_bonuses numeric := 0;
  v_total_deductions numeric := 0;
  v_employee_count integer := 0;
  v_updated_count integer;
BEGIN
  IF v_actor_id IS NULL THEN
    RAISE EXCEPTION 'Authentication is required to generate payroll' USING ERRCODE = '28000';
  END IF;

  IF _tenant_id IS NULL OR _month IS NULL OR _year IS NULL
     OR _month NOT BETWEEN 1 AND 12 OR _year NOT BETWEEN 2020 AND 2100 THEN
    RAISE EXCEPTION 'Invalid payroll tenant or period' USING ERRCODE = '22023';
  END IF;

  IF NOT private.has_permission(v_actor_id, _tenant_id, 'payroll.run') THEN
    RAISE EXCEPTION 'Missing payroll.run permission' USING ERRCODE = '42501';
  END IF;

  v_is_super_owner := private.is_super_owner(v_actor_id);
  SELECT EXISTS (
    SELECT 1
    FROM public.user_roles ur
    WHERE ur.user_id = v_actor_id
      AND ur.tenant_id = _tenant_id
      AND ur.role = 'owner'
      AND ur.company_id IS NULL
      AND ur.branch_id IS NULL
  ) INTO v_is_tenant_owner;

  IF _branch_id IS NOT NULL THEN
    SELECT b.company_id
      INTO v_branch_company_id
    FROM public.branches b
    WHERE b.id = _branch_id
      AND b.tenant_id = _tenant_id
      AND b.is_active = true;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Requested branch does not exist or is inactive in this tenant'
        USING ERRCODE = 'P0002';
    END IF;

    IF NOT v_is_super_owner AND NOT v_is_tenant_owner AND NOT EXISTS (
      SELECT 1
      FROM public.user_roles ur
      WHERE ur.user_id = v_actor_id
        AND ur.tenant_id = _tenant_id
        AND (
          (
            ur.branch_id = _branch_id
            AND (ur.company_id IS NULL OR ur.company_id IS NOT DISTINCT FROM v_branch_company_id)
          )
          OR (
            ur.branch_id IS NULL
            AND v_branch_company_id IS NOT NULL
            AND ur.company_id = v_branch_company_id
          )
        )
    ) THEN
      RAISE EXCEPTION 'Requested branch is outside the actor company/branch membership'
        USING ERRCODE = '42501';
    END IF;
  ELSIF NOT v_is_super_owner AND NOT v_is_tenant_owner THEN
    SELECT p.company_id
      INTO v_actor_company_id
    FROM public.profiles p
    WHERE p.id = v_actor_id
      AND p.tenant_id = _tenant_id;

    IF v_actor_company_id IS NULL OR NOT EXISTS (
      SELECT 1
      FROM public.user_roles ur
      WHERE ur.user_id = v_actor_id
        AND ur.tenant_id = _tenant_id
        AND ur.company_id = v_actor_company_id
        AND ur.branch_id IS NULL
    ) THEN
      RAISE EXCEPTION 'Company-wide payroll requires a matching company membership'
        USING ERRCODE = '42501';
    END IF;
  END IF;

  v_start_date := make_date(_year, _month, 1);
  v_end_date := (v_start_date + interval '1 month - 1 day')::date;

  -- Serialize all payroll generation for the same tenant and period. The
  -- employee row locks below also prevent overlapping company/branch runs.
  PERFORM pg_advisory_xact_lock(
    hashtextextended(_tenant_id::text || ':' || _year::text || ':' || _month::text, 0)
  );

  SELECT pr.id, pr.created_by
    INTO v_run_id, v_existing_created_by
  FROM public.payroll_runs pr
  WHERE pr.tenant_id = _tenant_id
    AND pr.branch_id IS NOT DISTINCT FROM _branch_id
    AND pr.period_year = _year
    AND pr.period_month = _month
    AND pr.status <> 'rejected'
  FOR UPDATE;

  IF FOUND THEN
    IF v_existing_created_by IS DISTINCT FROM v_actor_id THEN
      RAISE EXCEPTION 'Payroll cycle already exists for this tenant, branch, and period'
        USING ERRCODE = '23505';
    END IF;

    SELECT count(*)::integer,
           round(coalesce(sum(pi.gross), 0), 2),
           round(coalesce(sum(pi.net), 0), 2),
           round(coalesce(sum(pi.bonuses_total), 0), 2),
           round(coalesce(sum(pi.deductions_total), 0), 2),
           count(*) FILTER (
             WHERE round(pi.net, 2) IS DISTINCT FROM round(pi.gross - pi.deductions_total, 2)
           )::integer
      INTO v_employee_count,
           v_existing_total_gross,
           v_existing_total_net,
           v_existing_total_bonuses,
           v_existing_total_deductions,
           v_existing_invalid_items
    FROM public.payroll_items pi
    WHERE pi.tenant_id = _tenant_id
      AND pi.payroll_run_id = v_run_id;

    IF v_employee_count = 0 THEN
      RAISE EXCEPTION 'Existing payroll cycle % has no employee snapshots; reconcile it before retrying', v_run_id
        USING ERRCODE = '23514';
    END IF;

    IF round((SELECT pr.total_gross FROM public.payroll_runs pr WHERE pr.id = v_run_id AND pr.tenant_id = _tenant_id), 2)
         IS DISTINCT FROM v_existing_total_gross
       OR round((SELECT pr.total_net FROM public.payroll_runs pr WHERE pr.id = v_run_id AND pr.tenant_id = _tenant_id), 2)
         IS DISTINCT FROM v_existing_total_net
       OR round((SELECT pr.total_bonuses FROM public.payroll_runs pr WHERE pr.id = v_run_id AND pr.tenant_id = _tenant_id), 2)
         IS DISTINCT FROM v_existing_total_bonuses
       OR round((SELECT pr.total_deductions FROM public.payroll_runs pr WHERE pr.id = v_run_id AND pr.tenant_id = _tenant_id), 2)
         IS DISTINCT FROM v_existing_total_deductions
       OR v_existing_invalid_items > 0 THEN
      RAISE EXCEPTION 'Existing payroll cycle % has inconsistent totals or item calculations; reconcile it before retrying', v_run_id
        USING ERRCODE = '23514';
    END IF;

    RETURN jsonb_build_object(
      'run_id', v_run_id,
      'employees_count', v_employee_count
    );
  END IF;

  INSERT INTO public.payroll_runs (
    tenant_id, branch_id, period_month, period_year, status, created_by
  ) VALUES (
    _tenant_id, _branch_id, _month, _year, 'draft', v_actor_id
  )
  RETURNING id INTO v_run_id;

  FOR v_employee IN
    SELECT
      e.id,
      e.base_salary,
      e.daily_salary,
      e.hourly_salary,
      e.salary_type,
      e.working_hours_per_day,
      e.working_days_per_month
    FROM public.employees e
    WHERE e.tenant_id = _tenant_id
      AND e.status = 'active'
      AND (
        (_branch_id IS NOT NULL AND e.branch_id = _branch_id)
        OR (
          _branch_id IS NULL
          AND (
            v_is_super_owner
            OR v_is_tenant_owner
            OR (
              v_actor_company_id IS NOT NULL
              AND (
                EXISTS (
                  SELECT 1
                  FROM public.branches employee_branch
                  WHERE employee_branch.id = e.branch_id
                    AND employee_branch.tenant_id = _tenant_id
                    AND employee_branch.company_id = v_actor_company_id
                )
                OR (
                  e.branch_id IS NULL
                  AND private.can_access_creator_company(_tenant_id, e.created_by)
                )
              )
            )
          )
        )
      )
    ORDER BY e.id
    FOR UPDATE OF e
  LOOP
    v_employee_count := v_employee_count + 1;

    -- An employee may belong to only one non-rejected payroll run per month,
    -- even when a tenant-wide run overlaps a branch-specific run.
    SELECT pr.id
      INTO v_existing_run_id
    FROM public.payroll_items pi
    JOIN public.payroll_runs pr
      ON pr.id = pi.payroll_run_id
     AND pr.tenant_id = pi.tenant_id
    WHERE pi.tenant_id = _tenant_id
      AND pi.employee_id = v_employee.id
      AND pr.period_year = _year
      AND pr.period_month = _month
      AND pr.status <> 'rejected'
    LIMIT 1
    FOR UPDATE OF pr;

    IF FOUND THEN
      RAISE EXCEPTION 'Employee % already belongs to another non-rejected payroll run for this period', v_employee.id
        USING ERRCODE = '23505';
    END IF;

    v_base_monthly := COALESCE(v_employee.base_salary, 0);
    IF v_base_monthly::text IN ('NaN', 'Infinity', '-Infinity')
       OR COALESCE(v_employee.daily_salary::text, '') IN ('NaN', 'Infinity', '-Infinity')
       OR COALESCE(v_employee.hourly_salary::text, '') IN ('NaN', 'Infinity', '-Infinity')
       OR COALESCE(v_employee.working_hours_per_day::text, '') IN ('NaN', 'Infinity', '-Infinity') THEN
      RAISE EXCEPTION 'Non-finite salary configuration for employee %', v_employee.id USING ERRCODE = '22003';
    END IF;
    IF v_base_monthly < 0
       OR COALESCE(v_employee.daily_salary, 0) < 0
       OR COALESCE(v_employee.hourly_salary, 0) < 0
       OR COALESCE(v_employee.working_days_per_month, 26) < 0
       OR COALESCE(v_employee.working_hours_per_day, 8) < 0 THEN
      RAISE EXCEPTION 'Negative salary or working-time configuration for employee %', v_employee.id
        USING ERRCODE = '22023';
    END IF;
    v_working_days := GREATEST(1, COALESCE(NULLIF(v_employee.working_days_per_month, 0), 26));
    v_working_hours_per_day := GREATEST(1, COALESCE(NULLIF(v_employee.working_hours_per_day, 0), 8));
    v_daily_rate := COALESCE(NULLIF(v_employee.daily_salary, 0), v_base_monthly / v_working_days);
    v_hourly_rate := COALESCE(NULLIF(v_employee.hourly_salary, 0), v_daily_rate / v_working_hours_per_day);
    IF v_daily_rate::text IN ('NaN', 'Infinity', '-Infinity')
       OR v_hourly_rate::text IN ('NaN', 'Infinity', '-Infinity') THEN
      RAISE EXCEPTION 'Non-finite calculated salary rate for employee %', v_employee.id USING ERRCODE = '22003';
    END IF;
    v_salary_type := COALESCE(v_employee.salary_type, 'monthly');
    IF v_salary_type NOT IN ('monthly', 'daily', 'hourly') THEN
      RAISE EXCEPTION 'Unsupported salary type for employee %', v_employee.id
        USING ERRCODE = '22023';
    END IF;

    v_bonus_ids := ARRAY[]::uuid[];
    v_deduction_ids := ARRAY[]::uuid[];
    v_bonus_details := '[]'::jsonb;
    v_deduction_details := '[]'::jsonb;
    v_bonus_total := 0;
    v_manual_deductions := 0;

    FOR v_bonus IN
      SELECT b.id, b.amount, b.reason, b.bonus_type, b.applied_date
      FROM public.bonuses b
      WHERE b.tenant_id = _tenant_id
        AND b.employee_id = v_employee.id
        AND b.payroll_item_id IS NULL
        AND b.applied_date BETWEEN v_start_date AND v_end_date
      ORDER BY b.id
      FOR UPDATE OF b
    LOOP
      IF v_bonus.amount::text IN ('NaN', 'Infinity', '-Infinity') THEN
        RAISE EXCEPTION 'Non-finite bonus amount for employee %', v_employee.id USING ERRCODE = '22003';
      END IF;
      IF v_bonus.amount < 0 THEN
        RAISE EXCEPTION 'Bonus amount cannot be negative for employee %', v_employee.id USING ERRCODE = '22023';
      END IF;
      v_bonus_ids := array_append(v_bonus_ids, v_bonus.id);
      v_bonus_details := v_bonus_details || jsonb_build_array(jsonb_build_object(
        'id', v_bonus.id, 'amount', v_bonus.amount, 'reason', v_bonus.reason,
        'type', v_bonus.bonus_type, 'applied_date', v_bonus.applied_date
      ));
      v_bonus_total := v_bonus_total + v_bonus.amount;
    END LOOP;

    FOR v_deduction IN
      SELECT d.id, d.amount, d.reason, d.deduction_type, d.applied_date
      FROM public.deductions d
      WHERE d.tenant_id = _tenant_id
        AND d.employee_id = v_employee.id
        AND d.payroll_item_id IS NULL
        AND d.applied_date BETWEEN v_start_date AND v_end_date
      ORDER BY d.id
      FOR UPDATE OF d
    LOOP
      IF v_deduction.amount::text IN ('NaN', 'Infinity', '-Infinity') THEN
        RAISE EXCEPTION 'Non-finite deduction amount for employee %', v_employee.id USING ERRCODE = '22003';
      END IF;
      IF v_deduction.amount < 0 THEN
        RAISE EXCEPTION 'Deduction amount cannot be negative for employee %', v_employee.id USING ERRCODE = '22023';
      END IF;
      v_deduction_ids := array_append(v_deduction_ids, v_deduction.id);
      v_deduction_details := v_deduction_details || jsonb_build_array(jsonb_build_object(
        'id', v_deduction.id, 'amount', v_deduction.amount, 'reason', v_deduction.reason,
        'type', v_deduction.deduction_type, 'applied_date', v_deduction.applied_date
      ));
      v_manual_deductions := v_manual_deductions + v_deduction.amount;
    END LOOP;

    v_present_days := 0;
    v_half_day_absent := 0;
    v_paid_leave_days := 0;
    v_holidays := 0;
    v_leave_days := 0;
    v_unexcused_absent := 0;
    v_total_late_minutes := 0;
    v_total_early_leave_minutes := 0;
    v_overtime_hours := 0;
    v_worked_hours := 0;

    FOR v_attendance IN
      SELECT a.date, a.status, a.hours_worked, a.late_minutes, a.early_leave_minutes, a.overtime_hours
      FROM public.attendance a
      WHERE a.tenant_id = _tenant_id
        AND a.employee_id = v_employee.id
        AND a.date BETWEEN v_start_date AND v_end_date
      ORDER BY a.date
      FOR SHARE OF a
    LOOP
      IF v_attendance.hours_worked::text IN ('NaN', 'Infinity', '-Infinity')
         OR COALESCE(v_attendance.late_minutes, 0)::text IN ('NaN', 'Infinity', '-Infinity')
         OR COALESCE(v_attendance.early_leave_minutes, 0)::text IN ('NaN', 'Infinity', '-Infinity')
         OR COALESCE(v_attendance.overtime_hours, 0)::text IN ('NaN', 'Infinity', '-Infinity') THEN
        RAISE EXCEPTION 'Non-finite attendance value for employee %', v_employee.id USING ERRCODE = '22003';
      END IF;
      IF v_attendance.hours_worked < 0
         OR COALESCE(v_attendance.late_minutes, 0) < 0
         OR COALESCE(v_attendance.early_leave_minutes, 0) < 0
         OR COALESCE(v_attendance.overtime_hours, 0) < 0 THEN
        RAISE EXCEPTION 'Negative attendance values are not valid for employee %', v_employee.id
          USING ERRCODE = '22023';
      END IF;

      IF v_attendance.status IN ('present','late','early_leave','overtime','mission','training') THEN
        v_present_days := v_present_days + 1;
      ELSIF v_attendance.status = 'half_day' THEN
        v_present_days := v_present_days + 0.5;
        v_half_day_absent := v_half_day_absent + 0.5;
      ELSIF v_attendance.status IN ('holiday','weekly_holiday','official_holiday') THEN
        v_holidays := v_holidays + 1;
      ELSIF v_attendance.status IN ('leave','annual_leave','sick_leave') THEN
        v_leave_days := v_leave_days + 1;
        v_leave_is_paid := false;
        SELECT lt.is_paid INTO v_leave_is_paid
          FROM public.leave_requests lr
          JOIN public.leave_types lt
            ON lt.id = lr.leave_type_id
           AND lt.tenant_id = lr.tenant_id
         WHERE lr.tenant_id = _tenant_id
           AND lr.employee_id = v_employee.id
           AND lr.status = 'approved'
           AND v_attendance.date BETWEEN lr.start_date AND lr.end_date
         ORDER BY lr.approved_at DESC NULLS LAST, lr.created_at DESC
         LIMIT 1
         FOR SHARE OF lr, lt;
        IF FOUND AND v_leave_is_paid IS TRUE THEN
          v_paid_leave_days := v_paid_leave_days + 1;
        ELSE
          v_unexcused_absent := v_unexcused_absent + 1;
        END IF;
      ELSIF v_attendance.status = 'absent_excused' THEN
        v_leave_days := v_leave_days + 1;
      ELSIF v_attendance.status IN ('absent','absent_unexcused','suspended') THEN
        v_unexcused_absent := v_unexcused_absent + 1;
      END IF;

      v_total_late_minutes := v_total_late_minutes + COALESCE(v_attendance.late_minutes, 0);
      v_total_early_leave_minutes := v_total_early_leave_minutes + COALESCE(v_attendance.early_leave_minutes, 0);
      v_overtime_hours := v_overtime_hours + COALESCE(v_attendance.overtime_hours, 0);
      v_worked_hours := v_worked_hours + COALESCE(v_attendance.hours_worked, 0);
    END LOOP;

    v_overtime_amount := round(v_overtime_hours * v_hourly_rate * 1.5, 2);
    IF v_salary_type = 'daily' THEN
      v_base_earnings := (v_present_days + v_paid_leave_days) * v_daily_rate;
    ELSIF v_salary_type = 'hourly' THEN
      v_base_earnings := GREATEST(0, v_worked_hours + (v_paid_leave_days * v_working_hours_per_day) - v_overtime_hours) * v_hourly_rate;
    ELSE
      v_base_earnings := v_base_monthly;
    END IF;

    v_absence_deduction := CASE
      WHEN v_salary_type = 'monthly' THEN round((v_unexcused_absent + v_half_day_absent) * v_daily_rate, 2)
      ELSE 0
    END;
    v_late_deduction := CASE
      WHEN v_salary_type = 'hourly' THEN 0
      ELSE round(((v_total_late_minutes + v_total_early_leave_minutes) / 60) * v_hourly_rate, 2)
    END;

    v_deductions_total := round(v_manual_deductions + v_absence_deduction + v_late_deduction, 2);
    v_gross := round(v_base_earnings + v_bonus_total + v_overtime_amount, 2);
    v_net := round(v_gross - v_deductions_total, 2);
    IF v_net < 0 THEN
      RAISE EXCEPTION 'Payroll deductions exceed gross earnings for employee %', v_employee.id
        USING ERRCODE = '23514';
    END IF;

    INSERT INTO public.payroll_items (
      tenant_id, payroll_run_id, employee_id, base_salary, daily_rate, hourly_rate,
      working_hours, attendance_days, overtime_hours, overtime_amount,
      absence_deduction, late_deduction, holidays_count, leave_days,
      bonuses_total, deductions_total, bonus_details, deduction_details, gross, net
    ) VALUES (
      _tenant_id, v_run_id, v_employee.id, v_base_monthly, v_daily_rate, v_hourly_rate,
      v_worked_hours, v_present_days, v_overtime_hours, v_overtime_amount,
      v_absence_deduction, v_late_deduction, v_holidays, v_leave_days,
      v_bonus_total, v_deductions_total, v_bonus_details, v_deduction_details, v_gross, v_net
    )
    RETURNING id INTO v_item_id;

    IF cardinality(v_bonus_ids) > 0 THEN
      UPDATE public.bonuses
      SET payroll_item_id = v_item_id
      WHERE id = ANY(v_bonus_ids)
        AND tenant_id = _tenant_id
        AND employee_id = v_employee.id
        AND payroll_item_id IS NULL;
      GET DIAGNOSTICS v_updated_count = ROW_COUNT;
      IF v_updated_count <> cardinality(v_bonus_ids) THEN
        RAISE EXCEPTION 'Bonus rows changed while payroll was being generated for employee %', v_employee.id
          USING ERRCODE = '40001';
      END IF;
    END IF;

    IF cardinality(v_deduction_ids) > 0 THEN
      UPDATE public.deductions
      SET payroll_item_id = v_item_id
      WHERE id = ANY(v_deduction_ids)
        AND tenant_id = _tenant_id
        AND employee_id = v_employee.id
        AND payroll_item_id IS NULL;
      GET DIAGNOSTICS v_updated_count = ROW_COUNT;
      IF v_updated_count <> cardinality(v_deduction_ids) THEN
        RAISE EXCEPTION 'Deduction rows changed while payroll was being generated for employee %', v_employee.id
          USING ERRCODE = '40001';
      END IF;
    END IF;

    v_total_gross := v_total_gross + v_gross;
    v_total_net := v_total_net + v_net;
    v_total_bonuses := v_total_bonuses + v_bonus_total;
    v_total_deductions := v_total_deductions + v_deductions_total;
  END LOOP;

  IF v_employee_count = 0 THEN
    RAISE EXCEPTION 'No active employees are available in the requested scope'
      USING ERRCODE = 'P0002';
  END IF;

  UPDATE public.payroll_runs
  SET total_gross = v_total_gross,
      total_net = v_total_net,
      total_bonuses = v_total_bonuses,
      total_deductions = v_total_deductions,
      updated_at = now()
  WHERE id = v_run_id
    AND tenant_id = _tenant_id;

  RETURN jsonb_build_object(
    'run_id', v_run_id,
    'employees_count', v_employee_count,
    'total_gross', v_total_gross,
    'total_net', v_total_net,
    'total_bonuses', v_total_bonuses,
    'total_deductions', v_total_deductions
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.run_monthly_payroll(
  _tenant_id uuid,
  _branch_id uuid,
  _month integer,
  _year integer
)
RETURNS jsonb
LANGUAGE sql
SECURITY INVOKER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
  SELECT private.run_monthly_payroll($1, $2, $3, $4);
$function$;

REVOKE ALL ON FUNCTION private.run_monthly_payroll(uuid, uuid, integer, integer)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.run_monthly_payroll(uuid, uuid, integer, integer)
  TO authenticated;

REVOKE ALL ON FUNCTION public.run_monthly_payroll(uuid, uuid, integer, integer)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.run_monthly_payroll(uuid, uuid, integer, integer)
  TO authenticated;

COMMIT;

-- END MIGRATION: 20261201030000_atomic_payroll_generation.sql



-- =====================================================================
-- SOURCE MIGRATION: 20261201040000_protect_financial_history_from_delete.sql
-- =====================================================================

-- Preserve posted sales, purchases, payments, refunds, returns, cash sessions,
-- and payroll history. Corrections must use explicit reversal/rejection flows.
BEGIN;

CREATE POLICY financial_history_no_delete_sales
  ON public.sales AS RESTRICTIVE FOR DELETE TO authenticated USING (false);
CREATE POLICY financial_history_no_delete_sale_items
  ON public.sale_items AS RESTRICTIVE FOR DELETE TO authenticated USING (false);
CREATE POLICY financial_history_no_delete_sale_refunds
  ON public.sale_refunds AS RESTRICTIVE FOR DELETE TO authenticated USING (false);
CREATE POLICY financial_history_no_delete_sale_refund_items
  ON public.sale_refund_items AS RESTRICTIVE FOR DELETE TO authenticated USING (false);

CREATE POLICY financial_history_no_delete_purchases
  ON public.purchases AS RESTRICTIVE FOR DELETE TO authenticated USING (false);
CREATE POLICY financial_history_no_delete_purchase_items
  ON public.purchase_items AS RESTRICTIVE FOR DELETE TO authenticated USING (false);
CREATE POLICY financial_history_no_delete_purchase_returns
  ON public.purchase_returns AS RESTRICTIVE FOR DELETE TO authenticated USING (false);
CREATE POLICY financial_history_no_delete_purchase_return_items
  ON public.purchase_return_items AS RESTRICTIVE FOR DELETE TO authenticated USING (false);

CREATE POLICY financial_history_no_delete_payments
  ON public.payments AS RESTRICTIVE FOR DELETE TO authenticated USING (false);
CREATE POLICY financial_history_no_delete_cash_sessions
  ON public.cash_sessions AS RESTRICTIVE FOR DELETE TO authenticated USING (false);
CREATE POLICY financial_history_no_delete_payroll_runs
  ON public.payroll_runs AS RESTRICTIVE FOR DELETE TO authenticated USING (false);
CREATE POLICY financial_history_no_delete_payroll_items
  ON public.payroll_items AS RESTRICTIVE FOR DELETE TO authenticated USING (false);

-- Pending compensation can still be corrected before payroll generation.
-- Once linked to a payroll item, its source record becomes immutable.
CREATE POLICY protect_payroll_linked_bonuses
  ON public.bonuses AS RESTRICTIVE FOR DELETE TO authenticated
  USING (payroll_item_id IS NULL);
CREATE POLICY protect_payroll_linked_deductions
  ON public.deductions AS RESTRICTIVE FOR DELETE TO authenticated
  USING (payroll_item_id IS NULL);

COMMENT ON POLICY financial_history_no_delete_sales ON public.sales IS
  'Posted sales are append-only; use cancellation/refund workflows instead of deleting invoices.';
COMMENT ON POLICY financial_history_no_delete_purchases ON public.purchases IS
  'Received purchases are append-only; use supplier-return workflows instead of deleting stock history.';
COMMENT ON POLICY financial_history_no_delete_payments ON public.payments IS
  'Payment rows are financial history and cannot be physically deleted by authenticated clients.';
COMMENT ON POLICY financial_history_no_delete_payroll_runs ON public.payroll_runs IS
  'Payroll runs, including rejected runs, remain as audit history.';
COMMENT ON POLICY protect_payroll_linked_bonuses ON public.bonuses IS
  'Bonus records linked to a payroll item cannot be deleted.';
COMMENT ON POLICY protect_payroll_linked_deductions ON public.deductions IS
  'Deduction records linked to a payroll item cannot be deleted.';

COMMIT;


-- END MIGRATION: 20261201040000_protect_financial_history_from_delete.sql



-- =====================================================================
-- SOURCE MIGRATION: 20261201050000_enforce_pos_sale_create_permission.sql
-- =====================================================================

-- The newer POS order RPC is SECURITY DEFINER and previously relied on
-- client-side permission gating plus the open cashier session. Enforce the
-- POS action permission and branch scope at the sales row boundary as well.
BEGIN;

CREATE OR REPLACE FUNCTION private.enforce_sale_create_authorization()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
DECLARE
  v_actor_id uuid := auth.uid();
  v_jwt_role text := auth.jwt() ->> 'role';
BEGIN
  IF v_actor_id IS NULL THEN
    IF v_jwt_role = 'service_role' OR session_user IN ('postgres', 'supabase_admin') THEN
      RETURN NEW;
    END IF;
    RAISE EXCEPTION 'Authenticated user is required to create a sale'
      USING ERRCODE = '28000';
  END IF;

  IF NEW.cashier_id IS DISTINCT FROM v_actor_id THEN
    RAISE EXCEPTION 'Sale cashier must match the authenticated user'
      USING ERRCODE = '42501';
  END IF;

  IF NOT public.has_permission(v_actor_id, NEW.tenant_id, 'pos.create_sale') THEN
    RAISE EXCEPTION 'Missing pos.create_sale permission'
      USING ERRCODE = '42501';
  END IF;

  IF NEW.branch_id IS NULL
     OR NOT private.can_access_branch(v_actor_id, NEW.tenant_id, NEW.branch_id) THEN
    RAISE EXCEPTION 'Sale branch is outside the authenticated user scope'
      USING ERRCODE = '42501';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM public.branches b
    WHERE b.id = NEW.branch_id
      AND b.tenant_id = NEW.tenant_id
      AND b.is_active = true
  ) THEN
    RAISE EXCEPTION 'Sale branch does not exist or is inactive in this tenant'
      USING ERRCODE = '23503';
  END IF;

  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_enforce_sale_create_authorization ON public.sales;
CREATE TRIGGER trg_enforce_sale_create_authorization
  BEFORE INSERT ON public.sales
  FOR EACH ROW
  EXECUTE FUNCTION private.enforce_sale_create_authorization();

REVOKE ALL ON FUNCTION private.enforce_sale_create_authorization()
  FROM PUBLIC, anon, authenticated, service_role;

COMMENT ON FUNCTION private.enforce_sale_create_authorization() IS
  'Enforces authenticated POS create permission and branch scope for every sales row insert, including SECURITY DEFINER checkout RPCs.';

COMMIT;


-- END MIGRATION: 20261201050000_enforce_pos_sale_create_permission.sql



-- =====================================================================
-- SOURCE MIGRATION: 20261201060000_pos_purchase_idempotency.sql
-- =====================================================================

-- Database-backed idempotency for POS checkout and purchase creation.
-- The wrapper functions serialize the same key, compare a canonical request
-- hash, and return the original committed row on a retry.
BEGIN;

ALTER TABLE public.sales
  ADD COLUMN IF NOT EXISTS idempotency_key uuid,
  ADD COLUMN IF NOT EXISTS idempotency_hash text;

ALTER TABLE public.purchases
  ADD COLUMN IF NOT EXISTS idempotency_key uuid,
  ADD COLUMN IF NOT EXISTS idempotency_hash text;

CREATE UNIQUE INDEX IF NOT EXISTS sales_tenant_cashier_idempotency_key_uidx
  ON public.sales (tenant_id, cashier_id, idempotency_key)
  WHERE idempotency_key IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS purchases_tenant_user_idempotency_key_uidx
  ON public.purchases (tenant_id, user_id, idempotency_key)
  WHERE idempotency_key IS NOT NULL;

COMMENT ON COLUMN public.sales.idempotency_key IS
  'Client-generated request key used to make POS checkout retries return the original sale.';
COMMENT ON COLUMN public.sales.idempotency_hash IS
  'Canonical SHA-256 request fingerprint used to reject accidental idempotency-key reuse with a different sale payload.';
COMMENT ON COLUMN public.purchases.idempotency_key IS
  'Client-generated request key used to make purchase creation retries return the original purchase.';
COMMENT ON COLUMN public.purchases.idempotency_hash IS
  'Canonical SHA-256 request fingerprint used to reject accidental idempotency-key reuse with a different purchase payload.';

CREATE TABLE IF NOT EXISTS private.idempotency_write_contexts (
  transaction_id bigint NOT NULL,
  backend_pid integer NOT NULL,
  actor_id uuid NOT NULL,
  table_name text NOT NULL,
  row_id uuid NOT NULL,
  PRIMARY KEY (transaction_id, backend_pid, table_name, row_id)
);
REVOKE ALL ON TABLE private.idempotency_write_contexts FROM PUBLIC, anon, authenticated, service_role;
COMMENT ON TABLE private.idempotency_write_contexts IS
  'One-time transaction-local capabilities consumed by idempotency metadata triggers; no API role can read or write this table.';

CREATE OR REPLACE FUNCTION private.guard_idempotency_metadata_update()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF NEW.idempotency_key IS NULL AND NEW.idempotency_hash IS NULL THEN
      RETURN NEW;
    END IF;
    RAISE EXCEPTION 'Authenticated clients cannot set idempotency metadata during insert'
      USING ERRCODE = '42501';
  END IF;
  IF NEW.idempotency_key IS NOT DISTINCT FROM OLD.idempotency_key
     AND NEW.idempotency_hash IS NOT DISTINCT FROM OLD.idempotency_hash THEN
    RETURN NEW;
  END IF;
  IF OLD.idempotency_key IS NOT NULL
     OR NEW.idempotency_key IS NULL
     OR NEW.idempotency_hash IS NULL THEN
    RAISE EXCEPTION 'Idempotency metadata can only be initialized once'
      USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM private.idempotency_write_contexts c
    WHERE c.transaction_id = txid_current()
      AND c.backend_pid = pg_backend_pid()
      AND c.actor_id = auth.uid()
      AND c.table_name = TG_TABLE_SCHEMA || '.' || TG_TABLE_NAME
      AND c.row_id = NEW.id
  ) THEN
    RAISE EXCEPTION 'Idempotency metadata can only be initialized by a trusted transaction wrapper'
      USING ERRCODE = '42501';
  END IF;
  DELETE FROM private.idempotency_write_contexts c
  WHERE c.transaction_id = txid_current()
    AND c.backend_pid = pg_backend_pid()
    AND c.actor_id = auth.uid()
    AND c.table_name = TG_TABLE_SCHEMA || '.' || TG_TABLE_NAME
    AND c.row_id = NEW.id;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_guard_sales_idempotency_insert ON public.sales;
CREATE TRIGGER trg_guard_sales_idempotency_insert
  BEFORE INSERT ON public.sales
  FOR EACH ROW EXECUTE FUNCTION private.guard_idempotency_metadata_update();

DROP TRIGGER IF EXISTS trg_guard_purchases_idempotency_insert ON public.purchases;
CREATE TRIGGER trg_guard_purchases_idempotency_insert
  BEFORE INSERT ON public.purchases
  FOR EACH ROW EXECUTE FUNCTION private.guard_idempotency_metadata_update();

DROP TRIGGER IF EXISTS trg_guard_sales_idempotency_metadata ON public.sales;
CREATE TRIGGER trg_guard_sales_idempotency_metadata
  BEFORE UPDATE OF idempotency_key, idempotency_hash ON public.sales
  FOR EACH ROW EXECUTE FUNCTION private.guard_idempotency_metadata_update();

DROP TRIGGER IF EXISTS trg_guard_purchases_idempotency_metadata ON public.purchases;
CREATE TRIGGER trg_guard_purchases_idempotency_metadata
  BEFORE UPDATE OF idempotency_key, idempotency_hash ON public.purchases
  FOR EACH ROW EXECUTE FUNCTION private.guard_idempotency_metadata_update();

REVOKE ALL ON FUNCTION private.guard_idempotency_metadata_update()
  FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION private.pos_request_hash(
  _tenant_id uuid,
  _branch_id uuid,
  _cashier_id uuid,
  _session_id uuid,
  _discount numeric,
  _customer_id uuid,
  _paid_amount numeric,
  _paid_method public.payment_method,
  _items jsonb,
  _order_type text,
  _table_id uuid,
  _delivery_customer_name text,
  _delivery_customer_phone text,
  _delivery_address text,
  _delivery_fee numeric,
  _promotion_id uuid
)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path = pg_catalog
AS $function$
  SELECT pg_catalog.encode(extensions.digest(pg_catalog.convert_to(jsonb_build_object(
    'tenant_id', _tenant_id,
    'branch_id', _branch_id,
    'cashier_id', _cashier_id,
    'session_id', _session_id,
    'discount', _discount,
    'customer_id', _customer_id,
    'paid_amount', _paid_amount,
    'paid_method', _paid_method::text,
    'items', _items,
    'order_type', _order_type,
    'table_id', _table_id,
    'delivery_customer_name', _delivery_customer_name,
    'delivery_customer_phone', _delivery_customer_phone,
    'delivery_address', _delivery_address,
    'delivery_fee', _delivery_fee,
    'promotion_id', _promotion_id
  )::text, 'UTF8'), 'sha256'), 'hex');
$function$;

CREATE OR REPLACE FUNCTION private.purchase_request_hash(
  _tenant_id uuid,
  _branch_id uuid,
  _user_id uuid,
  _supplier_id uuid,
  _reference text,
  _notes text,
  _items jsonb
)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path = pg_catalog
AS $function$
  SELECT pg_catalog.encode(extensions.digest(pg_catalog.convert_to(jsonb_build_object(
    'tenant_id', _tenant_id,
    'branch_id', _branch_id,
    'user_id', _user_id,
    'supplier_id', _supplier_id,
    'reference', _reference,
    'notes', _notes,
    'items', _items
  )::text, 'UTF8'), 'sha256'), 'hex');
$function$;

REVOKE ALL ON FUNCTION private.pos_request_hash(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid)
  FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION private.purchase_request_hash(uuid,uuid,uuid,uuid,text,text,jsonb)
  FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION private.create_pos_order_idempotent(
  _tenant_id uuid,
  _branch_id uuid,
  _cashier_id uuid,
  _session_id uuid,
  _discount numeric,
  _customer_id uuid,
  _paid_amount numeric,
  _paid_method public.payment_method,
  _items jsonb,
  _order_type text,
  _table_id uuid,
  _delivery_customer_name text,
  _delivery_customer_phone text,
  _delivery_address text,
  _delivery_fee numeric,
  _idempotency_key uuid
)
RETURNS public.sales
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
DECLARE
  v_actor_id uuid := auth.uid();
  v_request_hash text;
  v_sale public.sales;
BEGIN
  IF v_actor_id IS NULL OR _cashier_id IS DISTINCT FROM v_actor_id THEN
    RAISE EXCEPTION 'POS cashier must match the authenticated user'
      USING ERRCODE = '42501';
  END IF;
  IF _idempotency_key IS NULL THEN
    RAISE EXCEPTION 'POS idempotency key is required' USING ERRCODE = '22023';
  END IF;
  IF NOT public.has_permission(v_actor_id, _tenant_id, 'pos.create_sale') THEN
    RAISE EXCEPTION 'Missing pos.create_sale permission' USING ERRCODE = '42501';
  END IF;
  IF _branch_id IS NULL OR NOT private.can_access_branch(v_actor_id, _tenant_id, _branch_id) THEN
    RAISE EXCEPTION 'POS branch is outside the authenticated user scope' USING ERRCODE = '42501';
  END IF;

  v_request_hash := private.pos_request_hash(
    _tenant_id, _branch_id, _cashier_id, _session_id, _discount, _customer_id,
    _paid_amount, _paid_method, _items, _order_type, _table_id,
    _delivery_customer_name, _delivery_customer_phone, _delivery_address,
    _delivery_fee, NULL
  );

  PERFORM pg_advisory_xact_lock(hashtextextended(
    _tenant_id::text || ':pos:' || _cashier_id::text || ':' || _idempotency_key::text, 0
  ));

  SELECT s.* INTO v_sale
  FROM public.sales s
  WHERE s.tenant_id = _tenant_id
    AND s.cashier_id = _cashier_id
    AND s.idempotency_key = _idempotency_key
  FOR UPDATE;

  IF FOUND THEN
    IF v_sale.idempotency_hash IS DISTINCT FROM v_request_hash THEN
      RAISE EXCEPTION 'POS idempotency key was already used with a different request'
        USING ERRCODE = '22023';
    END IF;
    RETURN v_sale;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.branches b
    WHERE b.id = _branch_id AND b.tenant_id = _tenant_id AND b.is_active = true
  ) THEN
    RAISE EXCEPTION 'POS branch does not exist or is inactive' USING ERRCODE = '23503';
  END IF;

  v_sale := private.create_pos_order(
    _tenant_id, _branch_id, _cashier_id, _session_id, _discount, _customer_id,
    _paid_amount, _paid_method, _items, _order_type, _table_id,
    _delivery_customer_name, _delivery_customer_phone, _delivery_address, _delivery_fee
  );

  INSERT INTO private.idempotency_write_contexts(transaction_id, backend_pid, actor_id, table_name, row_id)
  VALUES (txid_current(), pg_backend_pid(), v_actor_id, 'public.sales', v_sale.id);

  UPDATE public.sales s
  SET idempotency_key = _idempotency_key,
      idempotency_hash = v_request_hash
  WHERE s.id = v_sale.id
    AND s.tenant_id = _tenant_id
    AND s.cashier_id = _cashier_id
  RETURNING s.* INTO v_sale;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Could not persist POS idempotency key' USING ERRCODE = '40001';
  END IF;

  RETURN v_sale;
END;
$function$;

CREATE OR REPLACE FUNCTION private.create_pos_order_with_promotion_idempotent(
  _tenant_id uuid,
  _branch_id uuid,
  _cashier_id uuid,
  _session_id uuid,
  _discount numeric,
  _customer_id uuid,
  _paid_amount numeric,
  _paid_method public.payment_method,
  _items jsonb,
  _order_type text,
  _table_id uuid,
  _delivery_customer_name text,
  _delivery_customer_phone text,
  _delivery_address text,
  _delivery_fee numeric,
  _promotion_id uuid,
  _idempotency_key uuid
)
RETURNS public.sales
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
DECLARE
  v_actor_id uuid := auth.uid();
  v_request_hash text;
  v_sale public.sales;
BEGIN
  IF v_actor_id IS NULL OR _cashier_id IS DISTINCT FROM v_actor_id THEN
    RAISE EXCEPTION 'POS cashier must match the authenticated user'
      USING ERRCODE = '42501';
  END IF;
  IF _idempotency_key IS NULL THEN
    RAISE EXCEPTION 'POS idempotency key is required' USING ERRCODE = '22023';
  END IF;
  IF NOT public.has_permission(v_actor_id, _tenant_id, 'pos.create_sale') THEN
    RAISE EXCEPTION 'Missing pos.create_sale permission' USING ERRCODE = '42501';
  END IF;
  IF _branch_id IS NULL OR NOT private.can_access_branch(v_actor_id, _tenant_id, _branch_id) THEN
    RAISE EXCEPTION 'POS branch is outside the authenticated user scope' USING ERRCODE = '42501';
  END IF;

  v_request_hash := private.pos_request_hash(
    _tenant_id, _branch_id, _cashier_id, _session_id, _discount, _customer_id,
    _paid_amount, _paid_method, _items, _order_type, _table_id,
    _delivery_customer_name, _delivery_customer_phone, _delivery_address,
    _delivery_fee, _promotion_id
  );

  PERFORM pg_advisory_xact_lock(hashtextextended(
    _tenant_id::text || ':pos:' || _cashier_id::text || ':' || _idempotency_key::text, 0
  ));

  SELECT s.* INTO v_sale
  FROM public.sales s
  WHERE s.tenant_id = _tenant_id
    AND s.cashier_id = _cashier_id
    AND s.idempotency_key = _idempotency_key
  FOR UPDATE;

  IF FOUND THEN
    IF v_sale.idempotency_hash IS DISTINCT FROM v_request_hash THEN
      RAISE EXCEPTION 'POS idempotency key was already used with a different request'
        USING ERRCODE = '22023';
    END IF;
    RETURN v_sale;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.branches b
    WHERE b.id = _branch_id AND b.tenant_id = _tenant_id AND b.is_active = true
  ) THEN
    RAISE EXCEPTION 'POS branch does not exist or is inactive' USING ERRCODE = '23503';
  END IF;

  v_sale := private.create_pos_order_with_promotion(
    _tenant_id, _branch_id, _cashier_id, _session_id, _discount, _customer_id,
    _paid_amount, _paid_method, _items, _order_type, _table_id,
    _delivery_customer_name, _delivery_customer_phone, _delivery_address,
    _delivery_fee, _promotion_id
  );

  INSERT INTO private.idempotency_write_contexts(transaction_id, backend_pid, actor_id, table_name, row_id)
  VALUES (txid_current(), pg_backend_pid(), v_actor_id, 'public.sales', v_sale.id);

  UPDATE public.sales s
  SET idempotency_key = _idempotency_key,
      idempotency_hash = v_request_hash
  WHERE s.id = v_sale.id
    AND s.tenant_id = _tenant_id
    AND s.cashier_id = _cashier_id
  RETURNING s.* INTO v_sale;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Could not persist POS idempotency key' USING ERRCODE = '40001';
  END IF;

  RETURN v_sale;
END;
$function$;

CREATE OR REPLACE FUNCTION private.create_purchase_with_items_idempotent(
  _tenant_id uuid,
  _branch_id uuid,
  _user_id uuid,
  _supplier_id uuid,
  _reference text,
  _notes text,
  _items jsonb,
  _idempotency_key uuid
)
RETURNS public.purchases
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
DECLARE
  v_actor_id uuid := auth.uid();
  v_request_hash text;
  v_purchase public.purchases;
BEGIN
  IF v_actor_id IS NULL OR _user_id IS DISTINCT FROM v_actor_id THEN
    RAISE EXCEPTION 'Purchase creator must match the authenticated user'
      USING ERRCODE = '42501';
  END IF;
  IF _idempotency_key IS NULL THEN
    RAISE EXCEPTION 'Purchase idempotency key is required' USING ERRCODE = '22023';
  END IF;
  IF NOT (
    public.has_permission(v_actor_id, _tenant_id, 'purchases.create')
    OR public.has_permission(v_actor_id, _tenant_id, 'purchases.manage')
  ) THEN
    RAISE EXCEPTION 'Missing purchase create permission' USING ERRCODE = '42501';
  END IF;

  IF _branch_id IS NULL OR NOT private.can_access_branch(v_actor_id, _tenant_id, _branch_id) THEN
    RAISE EXCEPTION 'Purchase branch is outside the authenticated user scope'
      USING ERRCODE = '42501';
  END IF;

  v_request_hash := private.purchase_request_hash(
    _tenant_id, _branch_id, _user_id, _supplier_id, _reference, _notes, _items
  );

  PERFORM pg_advisory_xact_lock(hashtextextended(
    _tenant_id::text || ':purchase:' || _user_id::text || ':' || _idempotency_key::text, 0
  ));

  SELECT p.* INTO v_purchase
  FROM public.purchases p
  WHERE p.tenant_id = _tenant_id
    AND p.user_id = _user_id
    AND p.idempotency_key = _idempotency_key
  FOR UPDATE;

  IF FOUND THEN
    IF v_purchase.idempotency_hash IS DISTINCT FROM v_request_hash THEN
      RAISE EXCEPTION 'Purchase idempotency key was already used with a different request'
        USING ERRCODE = '22023';
    END IF;
    RETURN v_purchase;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.branches b
    WHERE b.id = _branch_id AND b.tenant_id = _tenant_id AND b.is_active = true
  ) THEN
    RAISE EXCEPTION 'Purchase branch does not exist or is inactive'
      USING ERRCODE = '23503';
  END IF;

  v_purchase := private.create_purchase_with_items(
    _tenant_id, _branch_id, _user_id, _supplier_id, _reference, _notes, _items
  );

  INSERT INTO private.idempotency_write_contexts(transaction_id, backend_pid, actor_id, table_name, row_id)
  VALUES (txid_current(), pg_backend_pid(), v_actor_id, 'public.purchases', v_purchase.id);

  UPDATE public.purchases p
  SET idempotency_key = _idempotency_key,
      idempotency_hash = v_request_hash
  WHERE p.id = v_purchase.id
    AND p.tenant_id = _tenant_id
    AND p.user_id = _user_id
  RETURNING p.* INTO v_purchase;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Could not persist purchase idempotency key' USING ERRCODE = '40001';
  END IF;

  RETURN v_purchase;
END;
$function$;

REVOKE ALL ON FUNCTION private.create_pos_order_idempotent(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.create_pos_order_idempotent(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid)
  TO authenticated;

REVOKE ALL ON FUNCTION private.create_pos_order_with_promotion_idempotent(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid,uuid)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.create_pos_order_with_promotion_idempotent(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid,uuid)
  TO authenticated;

REVOKE ALL ON FUNCTION private.create_purchase_with_items_idempotent(uuid,uuid,uuid,uuid,text,text,jsonb,uuid)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.create_purchase_with_items_idempotent(uuid,uuid,uuid,uuid,text,text,jsonb,uuid)
  TO authenticated;


-- Public PostgREST entry points are SECURITY INVOKER only. The actual
-- privileged work stays in the non-exposed private schema, where each
-- SECURITY DEFINER function validates auth.uid() and the operation scope.
CREATE OR REPLACE FUNCTION public.create_pos_order_idempotent(
  _tenant_id uuid, _branch_id uuid, _cashier_id uuid, _session_id uuid,
  _discount numeric, _customer_id uuid, _paid_amount numeric,
  _paid_method public.payment_method, _items jsonb, _order_type text,
  _table_id uuid, _delivery_customer_name text, _delivery_customer_phone text,
  _delivery_address text, _delivery_fee numeric, _idempotency_key uuid
)
RETURNS public.sales
LANGUAGE sql
SECURITY INVOKER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
  SELECT private.create_pos_order_idempotent(
    $1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16
  );
$function$;

CREATE OR REPLACE FUNCTION public.create_pos_order_with_promotion_idempotent(
  _tenant_id uuid, _branch_id uuid, _cashier_id uuid, _session_id uuid,
  _discount numeric, _customer_id uuid, _paid_amount numeric,
  _paid_method public.payment_method, _items jsonb, _order_type text,
  _table_id uuid, _delivery_customer_name text, _delivery_customer_phone text,
  _delivery_address text, _delivery_fee numeric, _promotion_id uuid,
  _idempotency_key uuid
)
RETURNS public.sales
LANGUAGE sql
SECURITY INVOKER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
  SELECT private.create_pos_order_with_promotion_idempotent(
    $1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17
  );
$function$;

CREATE OR REPLACE FUNCTION public.create_purchase_with_items_idempotent(
  _tenant_id uuid, _branch_id uuid, _user_id uuid, _supplier_id uuid,
  _reference text, _notes text, _items jsonb, _idempotency_key uuid
)
RETURNS public.purchases
LANGUAGE sql
SECURITY INVOKER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
  SELECT private.create_purchase_with_items_idempotent(
    $1,$2,$3,$4,$5,$6,$7,$8
  );
$function$;



REVOKE ALL ON FUNCTION public.create_pos_order_idempotent(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.create_pos_order_idempotent(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid)
  TO authenticated;

REVOKE ALL ON FUNCTION public.create_pos_order_with_promotion_idempotent(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid,uuid)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.create_pos_order_with_promotion_idempotent(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid,uuid)
  TO authenticated;

REVOKE ALL ON FUNCTION public.create_purchase_with_items_idempotent(uuid,uuid,uuid,uuid,text,text,jsonb,uuid)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.create_purchase_with_items_idempotent(uuid,uuid,uuid,uuid,text,text,jsonb,uuid)
  TO authenticated;

COMMIT;


-- END MIGRATION: 20261201060000_pos_purchase_idempotency.sql


-- SOURCE MIGRATION: 20261201070000_allow_tenant_owner_branch_creation.sql
-- =====================================================================

-- Tenant-wide owners can create or move a branch into any company in their tenant.
-- Company-scoped owners/managers remain restricted to their assigned company.
-- This fixes the trigger-level denial without weakening the existing RLS policy.
begin;

-- A tenant owner is a tenant-wide owner, not an owner role scoped to one branch.
CREATE OR REPLACE FUNCTION private.is_tenant_owner_user(
  _user_id uuid,
  _tenant_id uuid
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
  SELECT _user_id = (SELECT auth.uid())
    AND EXISTS (
      SELECT 1
      FROM public.user_roles ur
      WHERE ur.user_id = _user_id
        AND ur.tenant_id = _tenant_id
        AND ur.role = 'owner'
        AND ur.company_id IS NULL
        AND ur.branch_id IS NULL
    );
$function$;

-- A branch-scoped owner may access only the assigned branch, not every branch
-- or branchless company record in the tenant.
CREATE OR REPLACE FUNCTION private.can_access_branch(
  _user_id uuid,
  _tenant_id uuid,
  _branch_id uuid
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
  SELECT _user_id = (SELECT auth.uid())
    AND (
      EXISTS (SELECT 1 FROM public.super_owners so WHERE so.user_id = _user_id)
      OR EXISTS (
        SELECT 1 FROM public.user_roles tenant_owner
        WHERE tenant_owner.user_id = _user_id
          AND tenant_owner.tenant_id = _tenant_id
          AND tenant_owner.role = 'owner'
          AND tenant_owner.company_id IS NULL
          AND tenant_owner.branch_id IS NULL
      )
      OR EXISTS (
        SELECT 1
        FROM public.user_roles ur
        JOIN public.branches b ON b.id = _branch_id AND b.tenant_id = _tenant_id
        WHERE ur.user_id = _user_id
          AND ur.tenant_id = _tenant_id
          AND (
            (ur.role IN ('owner','manager','accountant')
             AND ur.branch_id IS NULL
             AND (
               (ur.company_id IS NOT NULL AND b.company_id = ur.company_id)
               OR (ur.company_id IS NULL AND b.company_id IS NULL)
             ))
            OR (ur.branch_id = _branch_id AND (ur.company_id IS NULL OR b.company_id = ur.company_id))
          )
      )
    );
$function$;

CREATE OR REPLACE FUNCTION private.can_access_creator_company(
  _tenant_id uuid,
  _creator_id uuid
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
  SELECT (SELECT auth.uid()) IS NOT NULL
    AND _creator_id IS NOT NULL
    AND (
      EXISTS (SELECT 1 FROM public.super_owners so WHERE so.user_id = (SELECT auth.uid()))
      OR EXISTS (
        SELECT 1 FROM public.user_roles owner_role
        WHERE owner_role.user_id = (SELECT auth.uid())
          AND owner_role.tenant_id = _tenant_id
          AND owner_role.role = 'owner'
          AND owner_role.company_id IS NULL
          AND owner_role.branch_id IS NULL
      )
      OR EXISTS (
        SELECT 1
        FROM public.user_roles viewer
        JOIN public.profiles creator_profile
          ON creator_profile.id = _creator_id AND creator_profile.tenant_id = _tenant_id
        WHERE viewer.user_id = (SELECT auth.uid())
          AND viewer.tenant_id = _tenant_id
          AND viewer.company_id IS NOT NULL
          AND creator_profile.company_id = viewer.company_id
          AND (
            (viewer.branch_id IS NULL AND (
              creator_profile.branch_id IS NULL
              OR private.can_access_branch((SELECT auth.uid()), _tenant_id, creator_profile.branch_id)
            ))
            OR (viewer.branch_id IS NOT NULL AND creator_profile.branch_id = viewer.branch_id)
          )
          AND NOT EXISTS (
            SELECT 1 FROM public.user_roles conflicting_role
            LEFT JOIN public.branches conflicting_branch
              ON conflicting_branch.id = conflicting_role.branch_id
             AND conflicting_branch.tenant_id = conflicting_role.tenant_id
            WHERE conflicting_role.user_id = _creator_id
              AND conflicting_role.tenant_id = _tenant_id
              AND (
                (conflicting_role.company_id IS NOT NULL
                 AND conflicting_role.company_id <> creator_profile.company_id)
                OR (conflicting_role.company_id IS NOT NULL
                    AND conflicting_branch.company_id IS NOT NULL
                    AND conflicting_role.company_id <> conflicting_branch.company_id)
              )
          )
      )
      OR EXISTS (
        SELECT 1
        FROM public.user_roles viewer
        JOIN public.user_roles creator
          ON creator.tenant_id = viewer.tenant_id
         AND creator.company_id = viewer.company_id
        WHERE viewer.user_id = (SELECT auth.uid())
          AND viewer.tenant_id = _tenant_id
          AND viewer.company_id IS NOT NULL
          AND creator.user_id = _creator_id
          AND (viewer.branch_id IS NULL OR creator.branch_id = viewer.branch_id)
          AND NOT EXISTS (
            SELECT 1 FROM public.profiles p
            WHERE p.id = _creator_id AND p.tenant_id = _tenant_id
              AND (p.company_id IS NOT NULL OR p.branch_id IS NOT NULL)
          )
          AND (
            SELECT count(DISTINCT coalesce(creator_scope.company_id, creator_branch.company_id))
            FROM public.user_roles creator_scope
            LEFT JOIN public.branches creator_branch
              ON creator_branch.id = creator_scope.branch_id
             AND creator_branch.tenant_id = creator_scope.tenant_id
            WHERE creator_scope.user_id = _creator_id
              AND creator_scope.tenant_id = _tenant_id
              AND coalesce(creator_scope.company_id, creator_branch.company_id) IS NOT NULL
          ) = 1
          AND NOT EXISTS (
            SELECT 1
            FROM public.user_roles conflicting_role
            JOIN public.branches conflicting_branch
              ON conflicting_branch.id = conflicting_role.branch_id
             AND conflicting_branch.tenant_id = conflicting_role.tenant_id
            WHERE conflicting_role.user_id = _creator_id
              AND conflicting_role.tenant_id = _tenant_id
              AND conflicting_role.company_id IS NOT NULL
              AND conflicting_branch.company_id IS NOT NULL
              AND conflicting_role.company_id <> conflicting_branch.company_id
          )
          AND NOT EXISTS (
            SELECT 1 FROM public.user_roles creator_owner
            WHERE creator_owner.user_id = _creator_id
              AND creator_owner.tenant_id = _tenant_id
              AND creator_owner.role = 'owner'
              AND creator_owner.company_id IS NULL
              AND creator_owner.branch_id IS NULL
          )
      )
    );
$function$;

create or replace function private.assign_creator_and_validate_branch_company()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, private, pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_company uuid;
  v_company_count integer;
  v_is_super boolean;
begin
  v_is_super := exists (select 1 from public.super_owners so where so.user_id = v_uid);

  if tg_table_name in ('customers','suppliers','products') then
    if tg_op = 'INSERT' then
      if new.created_by is null then new.created_by := v_uid; end if;
      if not v_is_super and new.created_by is distinct from v_uid then
        raise exception 'Creator must be the authenticated user' using errcode='42501';
      end if;
    elsif new.created_by is distinct from old.created_by and not v_is_super then
      raise exception 'Record creator is immutable' using errcode='42501';
    end if;
    return new;
  end if;

  if tg_table_name = 'branches' then
    if new.company_id is null then
      select count(distinct ur.company_id), min(ur.company_id::text)::uuid
        into v_company_count, v_company
      from public.user_roles ur
      where ur.user_id = v_uid and ur.tenant_id = new.tenant_id and ur.company_id is not null;
      if v_company_count = 1 then
        new.company_id := v_company;
      else
        select count(*), min(c.id::text)::uuid
          into v_company_count, v_company
        from public.companies c where c.tenant_id = new.tenant_id;
        if v_company_count = 1 then new.company_id := v_company; end if;
      end if;
    end if;

    if new.company_id is null and exists (
      select 1 from public.companies c where c.tenant_id = new.tenant_id
    ) then
      raise exception 'Select the company that owns this branch' using errcode='23502';
    end if;

    if new.company_id is not null and not exists (
      select 1 from public.companies c
      where c.id = new.company_id and c.tenant_id = new.tenant_id
    ) then
      raise exception 'Branch company must belong to the same tenant' using errcode='23514';
    end if;

    -- Tenant owners have an explicit tenant-wide membership (owner + NULL
    -- company_id). Company managers must still match the selected company.
    if not v_is_super
      and not private.is_tenant_owner_user(v_uid, new.tenant_id)
      and new.company_id is not null
      and not exists (
        select 1 from public.user_roles ur
        where ur.user_id = v_uid and ur.tenant_id = new.tenant_id
          and ur.company_id = new.company_id and ur.role in ('owner','manager')
      )
    then
      raise exception 'You cannot create or move a branch outside your company' using errcode='42501';
    end if;
  end if;
  return new;
end;
$$;


commit;


-- END MIGRATION: 20261201070000_allow_tenant_owner_branch_creation.sql

-- =====================================================================
-- SOURCE MIGRATION: 20261201080000_preserve_rejected_payroll_history.sql
-- Preserve payroll calculation snapshots when a run is rejected.
-- Compensation source rows are released for a corrected rerun, but historical
-- payroll_items and the rejected run's totals/details remain immutable evidence.
BEGIN;

CREATE OR REPLACE FUNCTION public.reject_payroll_run(
  _run_id uuid,
  _tenant_id uuid,
  _reason text,
  _actor_id uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $function$
DECLARE
  locked_run public.payroll_runs%ROWTYPE;
BEGIN
  IF _reason IS NULL OR length(btrim(_reason)) = 0 OR length(_reason) > 500 THEN
    RAISE EXCEPTION 'A rejection reason between 1 and 500 characters is required'
      USING ERRCODE = '22023';
  END IF;

  IF _actor_id IS NULL THEN
    RAISE EXCEPTION 'A rejection actor is required' USING ERRCODE = '42501';
  END IF;

  SELECT *
    INTO locked_run
    FROM public.payroll_runs
   WHERE id = _run_id
     AND tenant_id = _tenant_id
   FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Payroll run not found in the requested tenant'
      USING ERRCODE = 'P0002';
  END IF;

  IF locked_run.status NOT IN ('draft', 'approved') THEN
    RAISE EXCEPTION 'Only draft or approved payroll runs can be rejected'
      USING ERRCODE = '55000';
  END IF;

  -- Backfill historical items created before the JSON detail columns
  -- existed. This preserves the exact bonus/deduction evidence before the
  -- source rows are released for a corrected payroll run.
  UPDATE public.payroll_items pi
     SET bonus_details = COALESCE((
           SELECT jsonb_agg(jsonb_build_object(
             'id', b.id,
             'amount', b.amount,
             'reason', b.reason,
             'type', b.bonus_type,
             'applied_date', b.applied_date
           ) ORDER BY b.id)
           FROM public.bonuses b
           WHERE b.payroll_item_id = pi.id
             AND b.tenant_id = _tenant_id
         ), '[]'::jsonb),
         deduction_details = COALESCE((
           SELECT jsonb_agg(jsonb_build_object(
             'id', d.id,
             'amount', d.amount,
             'reason', d.reason,
             'type', d.deduction_type,
             'applied_date', d.applied_date
           ) ORDER BY d.id)
           FROM public.deductions d
           WHERE d.payroll_item_id = pi.id
             AND d.tenant_id = _tenant_id
         ), '[]'::jsonb)
   WHERE pi.payroll_run_id = _run_id
     AND pi.tenant_id = _tenant_id;

  -- Release the source adjustments for a corrected run. The original
  -- amounts/reasons/types/dates are now retained on the historical item.
  UPDATE public.bonuses
     SET payroll_item_id = NULL
   WHERE tenant_id = _tenant_id
     AND payroll_item_id IN (
       SELECT id
       FROM public.payroll_items
       WHERE payroll_run_id = _run_id
         AND tenant_id = _tenant_id
     );

  UPDATE public.deductions
     SET payroll_item_id = NULL
   WHERE tenant_id = _tenant_id
     AND payroll_item_id IN (
       SELECT id
       FROM public.payroll_items
       WHERE payroll_run_id = _run_id
         AND tenant_id = _tenant_id
     );

  -- Intentionally do not delete payroll_items or zero the run totals:
  -- rejected calculations remain available for audit and reconciliation.
  UPDATE public.payroll_runs
     SET status = 'rejected',
         rejection_reason = _reason,
         rejected_by = _actor_id,
         rejected_at = now(),
         updated_at = now()
   WHERE id = _run_id
     AND tenant_id = _tenant_id;
END;
$function$;

REVOKE ALL ON FUNCTION public.reject_payroll_run(uuid, uuid, text, uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.reject_payroll_run(uuid, uuid, text, uuid) FROM anon;
REVOKE ALL ON FUNCTION public.reject_payroll_run(uuid, uuid, text, uuid) FROM authenticated;
GRANT EXECUTE ON FUNCTION public.reject_payroll_run(uuid, uuid, text, uuid) TO service_role;

COMMIT;

-- END MIGRATION: 20261201080000_preserve_rejected_payroll_history.sql



-- =====================================================================
-- SOURCE MIGRATION: 20261201090000_idempotent_refunds_and_purchase_returns.sql
-- =====================================================================

-- Idempotent refund and supplier-return requests. A lost network response
-- must never turn a retry into a second refund or a second stock deduction.
BEGIN;

ALTER TABLE public.sale_refunds
  ADD COLUMN IF NOT EXISTS idempotency_key uuid,
  ADD COLUMN IF NOT EXISTS idempotency_hash text;

ALTER TABLE public.purchase_returns
  ADD COLUMN IF NOT EXISTS idempotency_key uuid,
  ADD COLUMN IF NOT EXISTS idempotency_hash text;

CREATE UNIQUE INDEX IF NOT EXISTS sale_refunds_tenant_actor_idempotency_key_uidx
  ON public.sale_refunds (tenant_id, processed_by, idempotency_key)
  WHERE idempotency_key IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS purchase_returns_tenant_actor_idempotency_key_uidx
  ON public.purchase_returns (tenant_id, processed_by, idempotency_key)
  WHERE idempotency_key IS NOT NULL;

DROP TRIGGER IF EXISTS trg_guard_sale_refunds_idempotency_insert ON public.sale_refunds;
CREATE TRIGGER trg_guard_sale_refunds_idempotency_insert
  BEFORE INSERT ON public.sale_refunds
  FOR EACH ROW EXECUTE FUNCTION private.guard_idempotency_metadata_update();

DROP TRIGGER IF EXISTS trg_guard_purchase_returns_idempotency_insert ON public.purchase_returns;
CREATE TRIGGER trg_guard_purchase_returns_idempotency_insert
  BEFORE INSERT ON public.purchase_returns
  FOR EACH ROW EXECUTE FUNCTION private.guard_idempotency_metadata_update();

DROP TRIGGER IF EXISTS trg_guard_sale_refunds_idempotency_metadata ON public.sale_refunds;
CREATE TRIGGER trg_guard_sale_refunds_idempotency_metadata
  BEFORE UPDATE OF idempotency_key, idempotency_hash ON public.sale_refunds
  FOR EACH ROW EXECUTE FUNCTION private.guard_idempotency_metadata_update();

DROP TRIGGER IF EXISTS trg_guard_purchase_returns_idempotency_metadata ON public.purchase_returns;
CREATE TRIGGER trg_guard_purchase_returns_idempotency_metadata
  BEFORE UPDATE OF idempotency_key, idempotency_hash ON public.purchase_returns
  FOR EACH ROW EXECUTE FUNCTION private.guard_idempotency_metadata_update();

COMMENT ON COLUMN public.sale_refunds.idempotency_key IS
  'Client request key preventing a retry from creating a duplicate refund or restock.';
COMMENT ON COLUMN public.sale_refunds.idempotency_hash IS
  'Canonical SHA-256 request fingerprint for safe refund retries.';
COMMENT ON COLUMN public.purchase_returns.idempotency_key IS
  'Client request key preventing a retry from creating a duplicate supplier return or stock deduction.';
COMMENT ON COLUMN public.purchase_returns.idempotency_hash IS
  'Canonical SHA-256 request fingerprint for safe supplier-return retries.';

CREATE OR REPLACE FUNCTION private.sale_refund_request_hash(
  _tenant_id uuid,
  _sale_id uuid,
  _reason text,
  _refund_method public.payment_method,
  _items jsonb
)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path = pg_catalog
AS $function$
  SELECT pg_catalog.encode(extensions.digest(pg_catalog.convert_to(jsonb_build_object(
    'tenant_id', _tenant_id,
    'sale_id', _sale_id,
    'reason', _reason,
    'refund_method', _refund_method::text,
    'items', _items
  )::text, 'UTF8'), 'sha256'), 'hex');
$function$;

CREATE OR REPLACE FUNCTION private.purchase_return_request_hash(
  _tenant_id uuid,
  _purchase_id uuid,
  _reason text,
  _items jsonb
)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path = pg_catalog
AS $function$
  SELECT pg_catalog.encode(extensions.digest(pg_catalog.convert_to(jsonb_build_object(
    'tenant_id', _tenant_id,
    'purchase_id', _purchase_id,
    'reason', _reason,
    'items', _items
  )::text, 'UTF8'), 'sha256'), 'hex');
$function$;

REVOKE ALL ON FUNCTION private.sale_refund_request_hash(uuid,uuid,text,public.payment_method,jsonb)
  FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION private.purchase_return_request_hash(uuid,uuid,text,jsonb)
  FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.create_sale_refund_idempotent(
  _tenant_id uuid,
  _sale_id uuid,
  _reason text,
  _refund_method public.payment_method,
  _items jsonb,
  _idempotency_key uuid
)
RETURNS public.sale_refunds
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
DECLARE
  v_actor_id uuid := auth.uid();
  v_branch_id uuid;
  v_request_hash text;
  v_refund public.sale_refunds;
BEGIN
  IF v_actor_id IS NULL THEN
    RAISE EXCEPTION 'Authentication is required to issue a refund'
      USING ERRCODE = '28000';
  END IF;
  IF _idempotency_key IS NULL THEN
    RAISE EXCEPTION 'Refund idempotency key is required'
      USING ERRCODE = '22023';
  END IF;
  IF NOT public.has_permission(v_actor_id, _tenant_id, 'sales.refund') THEN
    RAISE EXCEPTION 'Missing sales.refund permission'
      USING ERRCODE = '42501';
  END IF;

  SELECT s.branch_id INTO v_branch_id
  FROM public.sales s
  WHERE s.id = _sale_id AND s.tenant_id = _tenant_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Sale not found in this tenant' USING ERRCODE = 'P0002';
  END IF;
  IF NOT private.can_access_branch(v_actor_id, _tenant_id, v_branch_id) THEN
    RAISE EXCEPTION 'You cannot refund sales in this branch' USING ERRCODE = '42501';
  END IF;

  v_request_hash := private.sale_refund_request_hash(
    _tenant_id, _sale_id, btrim(_reason), _refund_method, _items
  );

  PERFORM pg_advisory_xact_lock(hashtextextended(
    _tenant_id::text || ':sale-refund:' || v_actor_id::text || ':' || _idempotency_key::text, 0
  ));

  SELECT r.* INTO v_refund
  FROM public.sale_refunds r
  WHERE r.tenant_id = _tenant_id
    AND r.processed_by = v_actor_id
    AND r.idempotency_key = _idempotency_key
  FOR UPDATE;

  IF FOUND THEN
    IF v_refund.idempotency_hash IS DISTINCT FROM v_request_hash THEN
      RAISE EXCEPTION 'Refund idempotency key was already used with a different request'
        USING ERRCODE = '22023';
    END IF;
    RETURN v_refund;
  END IF;

  v_refund := private.create_sale_refund(
    _tenant_id, _sale_id, _reason, _refund_method, _items
  );

  INSERT INTO private.idempotency_write_contexts(transaction_id, backend_pid, actor_id, table_name, row_id)
  VALUES (txid_current(), pg_backend_pid(), v_actor_id, 'public.sale_refunds', v_refund.id);
  UPDATE public.sale_refunds r
     SET idempotency_key = _idempotency_key,
         idempotency_hash = v_request_hash
   WHERE r.id = v_refund.id
     AND r.tenant_id = _tenant_id
     AND r.processed_by = v_actor_id
  RETURNING r.* INTO v_refund;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Could not persist refund idempotency key'
      USING ERRCODE = '40001';
  END IF;

  RETURN v_refund;
END;
$function$;

CREATE OR REPLACE FUNCTION public.create_purchase_return_idempotent(
  _tenant_id uuid,
  _purchase_id uuid,
  _reason text,
  _items jsonb,
  _idempotency_key uuid
)
RETURNS public.purchase_returns
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
DECLARE
  v_actor_id uuid := auth.uid();
  v_branch_id uuid;
  v_request_hash text;
  v_return public.purchase_returns;
BEGIN
  IF v_actor_id IS NULL THEN
    RAISE EXCEPTION 'Authentication is required to return a purchase'
      USING ERRCODE = '28000';
  END IF;
  IF _idempotency_key IS NULL THEN
    RAISE EXCEPTION 'Purchase-return idempotency key is required'
      USING ERRCODE = '22023';
  END IF;
  IF NOT (
    public.has_permission(v_actor_id, _tenant_id, 'purchases.returns.create')
    OR public.has_permission(v_actor_id, _tenant_id, 'purchases.manage')
  ) THEN
    RAISE EXCEPTION 'Missing purchase-return permission'
      USING ERRCODE = '42501';
  END IF;

  SELECT p.branch_id INTO v_branch_id
  FROM public.purchases p
  WHERE p.id = _purchase_id AND p.tenant_id = _tenant_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Purchase not found in this tenant' USING ERRCODE = 'P0002';
  END IF;
  IF NOT private.can_access_branch(v_actor_id, _tenant_id, v_branch_id) THEN
    RAISE EXCEPTION 'You cannot return purchases from this branch'
      USING ERRCODE = '42501';
  END IF;

  v_request_hash := private.purchase_return_request_hash(
    _tenant_id, _purchase_id, btrim(_reason), _items
  );

  PERFORM pg_advisory_xact_lock(hashtextextended(
    _tenant_id::text || ':purchase-return:' || v_actor_id::text || ':' || _idempotency_key::text, 0
  ));

  SELECT r.* INTO v_return
  FROM public.purchase_returns r
  WHERE r.tenant_id = _tenant_id
    AND r.processed_by = v_actor_id
    AND r.idempotency_key = _idempotency_key
  FOR UPDATE;

  IF FOUND THEN
    IF v_return.idempotency_hash IS DISTINCT FROM v_request_hash THEN
      RAISE EXCEPTION 'Purchase-return idempotency key was already used with a different request'
        USING ERRCODE = '22023';
    END IF;
    RETURN v_return;
  END IF;

  v_return := private.create_purchase_return(
    _tenant_id, _purchase_id, _reason, _items
  );

  INSERT INTO private.idempotency_write_contexts(transaction_id, backend_pid, actor_id, table_name, row_id)
  VALUES (txid_current(), pg_backend_pid(), v_actor_id, 'public.purchase_returns', v_return.id);
  UPDATE public.purchase_returns r
     SET idempotency_key = _idempotency_key,
         idempotency_hash = v_request_hash
   WHERE r.id = v_return.id
     AND r.tenant_id = _tenant_id
     AND r.processed_by = v_actor_id
  RETURNING r.* INTO v_return;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Could not persist purchase-return idempotency key'
      USING ERRCODE = '40001';
  END IF;

  RETURN v_return;
END;
$function$;

REVOKE ALL ON FUNCTION public.create_sale_refund_idempotent(uuid,uuid,text,public.payment_method,jsonb,uuid)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.create_sale_refund_idempotent(uuid,uuid,text,public.payment_method,jsonb,uuid)
  TO authenticated;

REVOKE ALL ON FUNCTION public.create_purchase_return_idempotent(uuid,uuid,text,jsonb,uuid)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.create_purchase_return_idempotent(uuid,uuid,text,jsonb,uuid)
  TO authenticated;

COMMIT;


-- END MIGRATION: 20261201090000_idempotent_refunds_and_purchase_returns.sql



-- =====================================================================
-- SOURCE MIGRATION: 20261201100000_idempotent_expense_creation.sql
-- =====================================================================

-- Prevent a lost response from creating duplicate expense records.
BEGIN;

ALTER TABLE public.expenses
  ADD COLUMN IF NOT EXISTS idempotency_key uuid,
  ADD COLUMN IF NOT EXISTS idempotency_hash text;

CREATE UNIQUE INDEX IF NOT EXISTS expenses_tenant_user_idempotency_key_uidx
  ON public.expenses (tenant_id, user_id, idempotency_key)
  WHERE idempotency_key IS NOT NULL;

DROP TRIGGER IF EXISTS trg_guard_expenses_idempotency_insert ON public.expenses;
CREATE TRIGGER trg_guard_expenses_idempotency_insert
  BEFORE INSERT ON public.expenses
  FOR EACH ROW EXECUTE FUNCTION private.guard_idempotency_metadata_update();

DROP TRIGGER IF EXISTS trg_guard_expenses_idempotency_metadata ON public.expenses;
CREATE TRIGGER trg_guard_expenses_idempotency_metadata
  BEFORE UPDATE OF idempotency_key, idempotency_hash ON public.expenses
  FOR EACH ROW EXECUTE FUNCTION private.guard_idempotency_metadata_update();

COMMENT ON COLUMN public.expenses.idempotency_key IS
  'Client request key preventing duplicate expense entries after a lost response.';
COMMENT ON COLUMN public.expenses.idempotency_hash IS
  'Canonical request fingerprint used to validate expense retries.';

CREATE OR REPLACE FUNCTION private.require_expense_idempotency()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN NEW;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM private.idempotency_write_contexts c
    WHERE c.transaction_id = txid_current()
      AND c.backend_pid = pg_backend_pid()
      AND c.actor_id = auth.uid()
      AND c.table_name = 'public.expenses.insert'
      AND c.row_id = NEW.id
  ) THEN
    RAISE EXCEPTION 'Expenses must be created through the idempotent expense RPC'
      USING ERRCODE = '42501';
  END IF;
  DELETE FROM private.idempotency_write_contexts c
  WHERE c.transaction_id = txid_current()
    AND c.backend_pid = pg_backend_pid()
    AND c.actor_id = auth.uid()
    AND c.table_name = 'public.expenses.insert'
    AND c.row_id = NEW.id;
  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION private.require_expense_idempotency()
  FROM PUBLIC, anon, authenticated, service_role;

DROP TRIGGER IF EXISTS trg_require_expense_idempotency ON public.expenses;
CREATE TRIGGER trg_require_expense_idempotency
  BEFORE INSERT ON public.expenses
  FOR EACH ROW EXECUTE FUNCTION private.require_expense_idempotency();

CREATE OR REPLACE FUNCTION private.expense_request_hash(
  _tenant_id uuid,
  _branch_id uuid,
  _user_id uuid,
  _amount numeric,
  _category_id uuid,
  _description text,
  _paid_at date
)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path = pg_catalog
AS $function$
  SELECT pg_catalog.encode(extensions.digest(pg_catalog.convert_to(jsonb_build_object(
    'tenant_id', _tenant_id,
    'branch_id', _branch_id,
    'user_id', _user_id,
    'amount', _amount,
    'category_id', _category_id,
    'description', _description,
    'paid_at', _paid_at
  )::text, 'UTF8'), 'sha256'), 'hex');
$function$;

REVOKE ALL ON FUNCTION private.expense_request_hash(uuid,uuid,uuid,numeric,uuid,text,date)
  FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.create_expense_idempotent(
  _tenant_id uuid,
  _branch_id uuid,
  _user_id uuid,
  _amount numeric,
  _category_id uuid,
  _description text,
  _paid_at date,
  _idempotency_key uuid
)
RETURNS public.expenses
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
DECLARE
  v_actor_id uuid := auth.uid();
  v_request_hash text;
  v_expense_id uuid := gen_random_uuid();
  v_expense public.expenses;
BEGIN
  IF v_actor_id IS NULL OR _user_id IS DISTINCT FROM v_actor_id THEN
    RAISE EXCEPTION 'Expense creator must match the authenticated user'
      USING ERRCODE = '42501';
  END IF;
  IF _idempotency_key IS NULL THEN
    RAISE EXCEPTION 'Expense idempotency key is required'
      USING ERRCODE = '22023';
  END IF;
  IF _tenant_id IS NULL OR _amount IS NULL
     OR _amount <= 0 OR _amount::text IN ('NaN', 'Infinity', '-Infinity')
     OR _paid_at IS NULL THEN
    RAISE EXCEPTION 'Invalid expense amount or date'
      USING ERRCODE = '22023';
  END IF;
  IF NOT (
    public.has_permission(v_actor_id, _tenant_id, 'expenses.create')
    OR public.has_permission(v_actor_id, _tenant_id, 'expenses.manage')
  ) THEN
    RAISE EXCEPTION 'Missing expense create permission'
      USING ERRCODE = '42501';
  END IF;

  IF _branch_id IS NOT NULL THEN
    IF NOT private.can_access_branch(v_actor_id, _tenant_id, _branch_id)
       OR NOT EXISTS (
         SELECT 1 FROM public.branches b
         WHERE b.id = _branch_id AND b.tenant_id = _tenant_id
       ) THEN
      RAISE EXCEPTION 'Expense branch is outside the authenticated user scope'
        USING ERRCODE = '42501';
    END IF;
  ELSIF NOT private.can_manage_expenses(v_actor_id, _tenant_id)
     OR NOT private.can_access_creator_company(_tenant_id, v_actor_id) THEN
    RAISE EXCEPTION 'Company-wide expense is outside the authenticated user scope'
      USING ERRCODE = '42501';
  END IF;

  IF _category_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.expense_categories ec
    WHERE ec.id = _category_id AND ec.tenant_id = _tenant_id
  ) THEN
    RAISE EXCEPTION 'Expense category does not belong to this tenant'
      USING ERRCODE = '23503';
  END IF;

  v_request_hash := private.expense_request_hash(
    _tenant_id, _branch_id, _user_id, _amount, _category_id, _description, _paid_at
  );

  PERFORM pg_advisory_xact_lock(hashtextextended(
    _tenant_id::text || ':expense:' || _user_id::text || ':' || _idempotency_key::text, 0
  ));

  SELECT e.* INTO v_expense
  FROM public.expenses e
  WHERE e.tenant_id = _tenant_id
    AND e.user_id = _user_id
    AND e.idempotency_key = _idempotency_key
  FOR UPDATE;

  IF FOUND THEN
    IF v_expense.idempotency_hash IS DISTINCT FROM v_request_hash THEN
      RAISE EXCEPTION 'Expense idempotency key was already used with a different request'
        USING ERRCODE = '22023';
    END IF;
    RETURN v_expense;
  END IF;

  INSERT INTO private.idempotency_write_contexts(transaction_id, backend_pid, actor_id, table_name, row_id)
  VALUES (txid_current(), pg_backend_pid(), v_actor_id, 'public.expenses.insert', v_expense_id);

  INSERT INTO public.expenses (
    id, tenant_id, branch_id, user_id, amount, category_id, description, paid_at
  ) VALUES (
    v_expense_id, _tenant_id, _branch_id, _user_id, _amount, _category_id, NULLIF(btrim(_description), ''), _paid_at
  )
  RETURNING * INTO v_expense;

  INSERT INTO private.idempotency_write_contexts(transaction_id, backend_pid, actor_id, table_name, row_id)
  VALUES (txid_current(), pg_backend_pid(), v_actor_id, 'public.expenses', v_expense.id);

  UPDATE public.expenses e
     SET idempotency_key = _idempotency_key,
         idempotency_hash = v_request_hash
   WHERE e.id = v_expense.id
     AND e.tenant_id = _tenant_id
     AND e.user_id = _user_id
  RETURNING e.* INTO v_expense;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Could not persist expense idempotency key'
      USING ERRCODE = '40001';
  END IF;

  RETURN v_expense;
END;
$function$;

REVOKE ALL ON FUNCTION public.create_expense_idempotent(uuid,uuid,uuid,numeric,uuid,text,date,uuid)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.create_expense_idempotent(uuid,uuid,uuid,numeric,uuid,text,date,uuid)
  TO authenticated;

COMMIT;


-- END MIGRATION: 20261201100000_idempotent_expense_creation.sql






-- =====================================================================




-- =====================================================================
-- SOURCE MIGRATION: 20261201110000_customer_payment_idempotency_fingerprint.sql
-- =====================================================================

-- Make customer collection retries idempotent by request payload, not only key.
-- Serialize same-key requests before reading the prior result or invoice balance.
BEGIN;

ALTER TABLE public.customer_payments
  ADD COLUMN IF NOT EXISTS idempotency_hash text;

CREATE OR REPLACE FUNCTION private.customer_payment_request_hash(
  _tenant_id uuid,
  _sale_id uuid,
  _actor_id uuid,
  _amount numeric,
  _method public.payment_method,
  _cash_session_id uuid,
  _reference text,
  _notes text
)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path = pg_catalog
AS $function$
  SELECT pg_catalog.encode(extensions.digest(pg_catalog.convert_to(jsonb_build_object(
    'tenant_id', _tenant_id,
    'sale_id', _sale_id,
    'actor_id', _actor_id,
    'amount', _amount,
    'method', _method::text,
    'cash_session_id', _cash_session_id,
    'reference', NULLIF(pg_catalog.btrim(_reference), ''),
    'notes', NULLIF(pg_catalog.btrim(_notes), '')
  )::text, 'UTF8'), 'sha256'), 'hex');
$function$;

REVOKE ALL ON FUNCTION private.customer_payment_request_hash(uuid,uuid,uuid,numeric,public.payment_method,uuid,text,text)
  FROM PUBLIC, anon, authenticated, service_role;

-- Backfill fingerprints for payments created by the previous key-only RPC.
UPDATE public.customer_payments cp
SET idempotency_hash = private.customer_payment_request_hash(
  cp.tenant_id, cp.sale_id, cp.created_by, cp.amount, cp.method,
  cp.cash_session_id, cp.reference, cp.notes
)
WHERE cp.idempotency_hash IS NULL;

ALTER TABLE public.customer_payments
  ALTER COLUMN idempotency_hash SET NOT NULL;

CREATE OR REPLACE FUNCTION private.record_customer_payment(
  _tenant_id uuid,
  _sale_id uuid,
  _amount numeric,
  _method public.payment_method,
  _cash_session_id uuid,
  _reference text,
  _notes text,
  _idempotency_key uuid
)
RETURNS public.customer_payments
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
DECLARE
  v_actor_id uuid := auth.uid();
  v_sale public.sales%ROWTYPE;
  v_customer public.customers%ROWTYPE;
  v_existing public.customer_payments%ROWTYPE;
  v_paid numeric(14,2);
  v_due numeric(14,2);
  v_session public.cash_sessions%ROWTYPE;
  v_result public.customer_payments%ROWTYPE;
  v_request_hash text;
BEGIN
  IF v_actor_id IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;
  IF _tenant_id IS NULL OR _sale_id IS NULL
     OR _amount IS NULL OR _amount <= 0
     OR _amount::text IN ('NaN', 'Infinity', '-Infinity')
     OR _idempotency_key IS NULL OR _method IS NULL
     OR _method NOT IN ('cash','card','transfer') THEN
    RAISE EXCEPTION 'Invalid customer payment data' USING ERRCODE = '22023';
  END IF;
  IF NOT public.has_permission(v_actor_id, _tenant_id, 'customers.manage') THEN
    RAISE EXCEPTION 'Permission denied: customers.manage' USING ERRCODE = '42501';
  END IF;

  v_request_hash := private.customer_payment_request_hash(
    _tenant_id, _sale_id, v_actor_id, _amount, _method,
    _cash_session_id, _reference, _notes
  );

  -- A same-key retry must wait for the first transaction to commit before
  -- looking up its result. Locking only the sale row is insufficient because
  -- two concurrent partial payments can both pass the balance check.
  PERFORM pg_advisory_xact_lock(hashtextextended(
    _tenant_id::text || ':customer-payment:' || _idempotency_key::text, 0
  ));

  SELECT * INTO v_existing
  FROM public.customer_payments
  WHERE tenant_id = _tenant_id
    AND idempotency_key = _idempotency_key
  FOR UPDATE;

  IF FOUND THEN
    IF v_existing.created_by IS DISTINCT FROM v_actor_id
       OR v_existing.sale_id IS DISTINCT FROM _sale_id
       OR NOT private.can_access_branch(v_actor_id, _tenant_id, v_existing.branch_id) THEN
      RAISE EXCEPTION 'Idempotency key is already used by another payment context'
        USING ERRCODE = '42501';
    END IF;
    IF v_existing.idempotency_hash IS DISTINCT FROM v_request_hash THEN
      RAISE EXCEPTION 'Customer payment idempotency key was reused with a different request'
        USING ERRCODE = '22023';
    END IF;
    RETURN v_existing;
  END IF;

  SELECT * INTO v_sale
  FROM public.sales
  WHERE id = _sale_id AND tenant_id = _tenant_id
  FOR UPDATE;
  IF NOT FOUND OR v_sale.customer_id IS NULL OR v_sale.status <> 'completed' THEN
    RAISE EXCEPTION 'Customer invoice not found or not collectible'
      USING ERRCODE = 'P0002';
  END IF;
  IF NOT private.can_access_branch(v_actor_id, _tenant_id, v_sale.branch_id) THEN
    RAISE EXCEPTION 'Branch access denied' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_customer
  FROM public.customers
  WHERE id = v_sale.customer_id AND tenant_id = _tenant_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Customer not found' USING ERRCODE = 'P0002';
  END IF;

  SELECT COALESCE(sum(p.amount), 0) INTO v_paid
  FROM public.payments p
  WHERE p.sale_id = _sale_id AND p.tenant_id = _tenant_id;

  SELECT v_paid + COALESCE(sum(cp.amount), 0) INTO v_paid
  FROM public.customer_payments cp
  WHERE cp.sale_id = _sale_id AND cp.tenant_id = _tenant_id;

  SELECT COALESCE(sum(r.total), 0) INTO v_due
  FROM public.sale_refunds r
  WHERE r.sale_id = _sale_id AND r.tenant_id = _tenant_id;

  v_due := greatest(round(v_sale.total - v_paid - v_due, 2), 0);
  IF _amount > v_due THEN
    RAISE EXCEPTION 'Payment exceeds outstanding invoice balance'
      USING ERRCODE = '22023';
  END IF;

  IF _method = 'cash' THEN
    IF _cash_session_id IS NULL THEN
      RAISE EXCEPTION 'Cash collection requires an open cashier session'
        USING ERRCODE = '22023';
    END IF;
    SELECT * INTO v_session
    FROM public.cash_sessions
    WHERE id = _cash_session_id
      AND tenant_id = _tenant_id
      AND branch_id = v_sale.branch_id
    FOR UPDATE;
    IF NOT FOUND OR v_session.status <> 'open' THEN
      RAISE EXCEPTION 'Cash session is not open for this branch'
        USING ERRCODE = '55000';
    END IF;
    IF v_session.cashier_id <> v_actor_id
       AND NOT private.is_tenant_admin(v_actor_id, _tenant_id)
       AND NOT public.is_super_owner(v_actor_id) THEN
      RAISE EXCEPTION 'Cannot use another cashier session'
        USING ERRCODE = '42501';
    END IF;
  ELSIF _cash_session_id IS NOT NULL THEN
    RAISE EXCEPTION 'Only cash collections can use a cash session'
      USING ERRCODE = '22023';
  END IF;

  INSERT INTO public.customer_payments(
    tenant_id, branch_id, customer_id, sale_id, amount, method,
    cash_session_id, reference, notes, idempotency_key, idempotency_hash, created_by
  ) VALUES (
    _tenant_id, v_sale.branch_id, v_sale.customer_id, _sale_id, _amount, _method,
    _cash_session_id, NULLIF(pg_catalog.btrim(_reference), ''),
    NULLIF(pg_catalog.btrim(_notes), ''), _idempotency_key, v_request_hash, v_actor_id
  )
  RETURNING * INTO v_result;

  RETURN v_result;
END;
$function$;

REVOKE ALL ON FUNCTION private.record_customer_payment(uuid,uuid,numeric,public.payment_method,uuid,text,text,uuid)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.record_customer_payment(uuid,uuid,numeric,public.payment_method,uuid,text,text,uuid)
  TO authenticated, service_role;

COMMIT;


-- END MIGRATION: 20261201110000_customer_payment_idempotency_fingerprint.sql



-- =====================================================================







-- =====================================================================



-- SOURCE MIGRATION: 20261201120000_harden_branch_access_tenant_scope.sql
-- =====================================================================

-- A tenant-wide owner and Super Owner may access only branch rows
-- that actually belong to the requested tenant. Preserve the existing
-- branchless-record semantics for those two tenant-wide roles.
BEGIN;

CREATE OR REPLACE FUNCTION private.can_access_branch(
  _user_id uuid,
  _tenant_id uuid,
  _branch_id uuid
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
  SELECT _user_id = (SELECT auth.uid())
    AND (
      (
        _branch_id IS NULL
        AND (
          EXISTS (
            SELECT 1 FROM public.super_owners so
            WHERE so.user_id = _user_id
          )
          OR EXISTS (
            SELECT 1 FROM public.user_roles tenant_owner
            WHERE tenant_owner.user_id = _user_id
              AND tenant_owner.tenant_id = _tenant_id
              AND tenant_owner.role = 'owner'
              AND tenant_owner.company_id IS NULL
              AND tenant_owner.branch_id IS NULL
          )
        )
      )
      OR (
        _branch_id IS NOT NULL
        AND EXISTS (
          SELECT 1
          FROM public.branches b
          WHERE b.id = _branch_id
            AND b.tenant_id = _tenant_id
            AND (
              EXISTS (
                SELECT 1 FROM public.super_owners so
                WHERE so.user_id = _user_id
              )
              OR EXISTS (
                SELECT 1 FROM public.user_roles tenant_owner
                WHERE tenant_owner.user_id = _user_id
                  AND tenant_owner.tenant_id = _tenant_id
                  AND tenant_owner.role = 'owner'
                  AND tenant_owner.company_id IS NULL
                  AND tenant_owner.branch_id IS NULL
              )
              OR EXISTS (
                SELECT 1
                FROM public.user_roles ur
                WHERE ur.user_id = _user_id
                  AND ur.tenant_id = _tenant_id
                  AND (
                    (
                      ur.role IN ('owner', 'manager', 'accountant')
                      AND ur.branch_id IS NULL
                      AND (
                        (ur.company_id IS NOT NULL AND b.company_id = ur.company_id)
                        OR (ur.company_id IS NULL AND b.company_id IS NULL)
                      )
                    )
                    OR (
                      ur.branch_id = _branch_id
                      AND (ur.company_id IS NULL OR b.company_id = ur.company_id)
                    )
                  )
              )
            )
        )
      )
    );
$function$;

COMMENT ON FUNCTION private.can_access_branch(uuid, uuid, uuid) IS
  'Validates the branch belongs to the requested tenant before granting Super Owner, tenant-owner, company, or branch-scoped access; null branch remains tenant-wide only for Super Owners and tenant owners.';

COMMIT;


-- END MIGRATION: 20261201120000_harden_branch_access_tenant_scope.sql


-- SOURCE MIGRATION: 20261201130000_idempotent_supplier_payments.sql
-- =====================================================================

-- Idempotent supplier-payment ledger writes; a retry must not duplicate a
-- payable settlement or its audit entry after a lost network response.
BEGIN;

ALTER TABLE public.supplier_payments
  ADD COLUMN IF NOT EXISTS idempotency_key uuid,
  ADD COLUMN IF NOT EXISTS idempotency_hash text;

CREATE UNIQUE INDEX IF NOT EXISTS supplier_payments_tenant_actor_idempotency_key_uidx
  ON public.supplier_payments (tenant_id, created_by, idempotency_key)
  WHERE idempotency_key IS NOT NULL;

DROP TRIGGER IF EXISTS trg_guard_supplier_payments_idempotency_insert ON public.supplier_payments;
CREATE TRIGGER trg_guard_supplier_payments_idempotency_insert
  BEFORE INSERT ON public.supplier_payments
  FOR EACH ROW EXECUTE FUNCTION private.guard_idempotency_metadata_update();

DROP TRIGGER IF EXISTS trg_guard_supplier_payments_idempotency_metadata ON public.supplier_payments;
CREATE TRIGGER trg_guard_supplier_payments_idempotency_metadata
  BEFORE UPDATE OF idempotency_key, idempotency_hash ON public.supplier_payments
  FOR EACH ROW EXECUTE FUNCTION private.guard_idempotency_metadata_update();

COMMENT ON COLUMN public.supplier_payments.idempotency_key IS
  'Client request key preventing duplicate supplier payments after a lost response.';
COMMENT ON COLUMN public.supplier_payments.idempotency_hash IS
  'SHA-256 request fingerprint for safe supplier-payment retries.';

CREATE OR REPLACE FUNCTION private.supplier_payment_request_hash(
  _tenant_id uuid,
  _branch_id uuid,
  _supplier_id uuid,
  _actor_id uuid,
  _amount numeric,
  _payment_method text,
  _cash_session_id uuid,
  _reference text,
  _notes text
)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path = pg_catalog
AS $function$
  SELECT pg_catalog.encode(extensions.digest(pg_catalog.convert_to(jsonb_build_object(
    'tenant_id', _tenant_id,
    'branch_id', _branch_id,
    'supplier_id', _supplier_id,
    'actor_id', _actor_id,
    'amount', _amount,
    'payment_method', _payment_method,
    'cash_session_id', _cash_session_id,
    'reference', NULLIF(pg_catalog.btrim(_reference), ''),
    'notes', NULLIF(pg_catalog.btrim(_notes), '')
  )::text, 'UTF8'), 'sha256'), 'hex');
$function$;

REVOKE ALL ON FUNCTION private.supplier_payment_request_hash(uuid,uuid,uuid,uuid,numeric,text,uuid,text,text)
  FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.create_supplier_payment_idempotent(
  _tenant_id uuid,
  _branch_id uuid,
  _supplier_id uuid,
  _amount numeric,
  _payment_method text,
  _cash_session_id uuid,
  _reference text,
  _notes text,
  _idempotency_key uuid
)
RETURNS public.supplier_payments
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
DECLARE
  v_actor_id uuid := auth.uid();
  v_request_hash text;
  v_payment public.supplier_payments;
  v_supplier public.suppliers%ROWTYPE;
  v_session public.cash_sessions%ROWTYPE;
BEGIN
  IF v_actor_id IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
  END IF;
  IF _idempotency_key IS NULL OR _tenant_id IS NULL OR _branch_id IS NULL
     OR _supplier_id IS NULL OR _amount IS NULL
     OR _amount <= 0 OR _amount::text IN ('NaN', 'Infinity', '-Infinity')
     OR _payment_method IS NULL
     OR _payment_method NOT IN ('cash', 'card', 'transfer', 'cheque', 'other')
     OR (_payment_method = 'cash' AND _cash_session_id IS NULL)
     OR (_payment_method <> 'cash' AND _cash_session_id IS NOT NULL) THEN
    RAISE EXCEPTION 'Invalid supplier payment details'
      USING ERRCODE = '22023';
  END IF;

  IF NOT (
    public.is_super_owner(v_actor_id)
    OR public.has_permission(v_actor_id, _tenant_id, 'suppliers.manage')
  ) THEN
    RAISE EXCEPTION 'Missing suppliers.manage permission'
      USING ERRCODE = '42501';
  END IF;
  IF NOT private.can_access_branch(v_actor_id, _tenant_id, _branch_id) THEN
    RAISE EXCEPTION 'Supplier payment branch is outside the authenticated user scope'
      USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.branches b
    WHERE b.id = _branch_id AND b.tenant_id = _tenant_id
  ) THEN
    RAISE EXCEPTION 'Supplier payment branch does not belong to this tenant'
      USING ERRCODE = '23503';
  END IF;
  v_request_hash := private.supplier_payment_request_hash(
    _tenant_id, _branch_id, _supplier_id, v_actor_id, _amount,
    _payment_method, _cash_session_id, _reference, _notes
  );

  PERFORM pg_advisory_xact_lock(hashtextextended(
    _tenant_id::text || ':supplier-payment:' || v_actor_id::text || ':' || _idempotency_key::text, 0
  ));

  SELECT p.* INTO v_payment
  FROM public.supplier_payments p
  WHERE p.tenant_id = _tenant_id
    AND p.created_by = v_actor_id
    AND p.idempotency_key = _idempotency_key
  FOR UPDATE;

  IF FOUND THEN
    IF v_payment.idempotency_hash IS DISTINCT FROM v_request_hash THEN
      RAISE EXCEPTION 'Supplier payment idempotency key was reused with a different request'
        USING ERRCODE = '22023';
    END IF;
    RETURN v_payment;
  END IF;

  SELECT * INTO v_supplier
  FROM public.suppliers s
  WHERE s.id = _supplier_id AND s.tenant_id = _tenant_id
  FOR UPDATE;
  IF NOT FOUND OR NOT v_supplier.is_active THEN
    RAISE EXCEPTION 'Supplier is missing or inactive'
      USING ERRCODE = '23503';
  END IF;

  IF _payment_method = 'cash' THEN
    SELECT * INTO v_session
    FROM public.cash_sessions cs
    WHERE cs.id = _cash_session_id
      AND cs.tenant_id = _tenant_id
      AND cs.branch_id = _branch_id
    FOR UPDATE;
    IF NOT FOUND OR v_session.status <> 'open' THEN
      RAISE EXCEPTION 'Cash session is not open for this branch'
        USING ERRCODE = '55000';
    END IF;
    IF v_session.cashier_id <> v_actor_id
       AND NOT private.is_tenant_admin(v_actor_id, _tenant_id)
       AND NOT public.is_super_owner(v_actor_id) THEN
      RAISE EXCEPTION 'Cannot use another cashier session'
        USING ERRCODE = '42501';
    END IF;
  END IF;

  INSERT INTO public.supplier_payments (
    tenant_id, branch_id, supplier_id, amount, payment_method,
    reference, notes, created_by, cash_session_id
  ) VALUES (
    _tenant_id, _branch_id, _supplier_id, _amount, _payment_method,
    NULLIF(pg_catalog.btrim(_reference), ''),
    NULLIF(pg_catalog.btrim(_notes), ''),
    v_actor_id, _cash_session_id
  )
  RETURNING * INTO v_payment;

  INSERT INTO private.idempotency_write_contexts(
    transaction_id, backend_pid, actor_id, table_name, row_id
  ) VALUES (
    txid_current(), pg_backend_pid(), v_actor_id, 'public.supplier_payments', v_payment.id
  );

  UPDATE public.supplier_payments p
     SET idempotency_key = _idempotency_key,
         idempotency_hash = v_request_hash
   WHERE p.id = v_payment.id
     AND p.tenant_id = _tenant_id
     AND p.created_by = v_actor_id
  RETURNING p.* INTO v_payment;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Could not persist supplier payment idempotency key'
      USING ERRCODE = '40001';
  END IF;

  RETURN v_payment;
END;
$function$;

REVOKE ALL ON FUNCTION public.create_supplier_payment_idempotent(uuid,uuid,uuid,numeric,text,uuid,text,text,uuid)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.create_supplier_payment_idempotent(uuid,uuid,uuid,numeric,text,uuid,text,text,uuid)
  TO authenticated;

COMMIT;


-- END MIGRATION: 20261201130000_idempotent_supplier_payments.sql


-- SOURCE MIGRATION: 20261201140000_private_idempotency_implementations.sql
-- =====================================================================

-- Keep exposed PostgREST entry points SECURITY INVOKER; privileged work lives in private functions.
BEGIN;

CREATE OR REPLACE FUNCTION private.create_sale_refund_idempotent(
  _tenant_id uuid,
  _sale_id uuid,
  _reason text,
  _refund_method public.payment_method,
  _items jsonb,
  _idempotency_key uuid
)
RETURNS public.sale_refunds
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
DECLARE
  v_actor_id uuid := auth.uid();
  v_branch_id uuid;
  v_request_hash text;
  v_refund public.sale_refunds;
BEGIN
  IF v_actor_id IS NULL THEN
    RAISE EXCEPTION 'Authentication is required to issue a refund'
      USING ERRCODE = '28000';
  END IF;
  IF _idempotency_key IS NULL THEN
    RAISE EXCEPTION 'Refund idempotency key is required'
      USING ERRCODE = '22023';
  END IF;
  IF NOT public.has_permission(v_actor_id, _tenant_id, 'sales.refund') THEN
    RAISE EXCEPTION 'Missing sales.refund permission'
      USING ERRCODE = '42501';
  END IF;

  SELECT s.branch_id INTO v_branch_id
  FROM public.sales s
  WHERE s.id = _sale_id AND s.tenant_id = _tenant_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Sale not found in this tenant' USING ERRCODE = 'P0002';
  END IF;
  IF NOT private.can_access_branch(v_actor_id, _tenant_id, v_branch_id) THEN
    RAISE EXCEPTION 'You cannot refund sales in this branch' USING ERRCODE = '42501';
  END IF;

  v_request_hash := private.sale_refund_request_hash(
    _tenant_id, _sale_id, btrim(_reason), _refund_method, _items
  );

  PERFORM pg_advisory_xact_lock(hashtextextended(
    _tenant_id::text || ':sale-refund:' || v_actor_id::text || ':' || _idempotency_key::text, 0
  ));

  SELECT r.* INTO v_refund
  FROM public.sale_refunds r
  WHERE r.tenant_id = _tenant_id
    AND r.processed_by = v_actor_id
    AND r.idempotency_key = _idempotency_key
  FOR UPDATE;

  IF FOUND THEN
    IF v_refund.idempotency_hash IS DISTINCT FROM v_request_hash THEN
      RAISE EXCEPTION 'Refund idempotency key was already used with a different request'
        USING ERRCODE = '22023';
    END IF;
    RETURN v_refund;
  END IF;

  v_refund := private.create_sale_refund(
    _tenant_id, _sale_id, _reason, _refund_method, _items
  );

  INSERT INTO private.idempotency_write_contexts(transaction_id, backend_pid, actor_id, table_name, row_id)
  VALUES (txid_current(), pg_backend_pid(), v_actor_id, 'public.sale_refunds', v_refund.id);
  UPDATE public.sale_refunds r
     SET idempotency_key = _idempotency_key,
         idempotency_hash = v_request_hash
   WHERE r.id = v_refund.id
     AND r.tenant_id = _tenant_id
     AND r.processed_by = v_actor_id
  RETURNING r.* INTO v_refund;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Could not persist refund idempotency key'
      USING ERRCODE = '40001';
  END IF;

  RETURN v_refund;
END;
$function$;

REVOKE ALL ON FUNCTION private.create_sale_refund_idempotent(uuid,uuid,text,public.payment_method,jsonb,uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.create_sale_refund_idempotent(uuid,uuid,text,public.payment_method,jsonb,uuid) TO authenticated;

CREATE OR REPLACE FUNCTION private.create_purchase_return_idempotent(
  _tenant_id uuid,
  _purchase_id uuid,
  _reason text,
  _items jsonb,
  _idempotency_key uuid
)
RETURNS public.purchase_returns
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
DECLARE
  v_actor_id uuid := auth.uid();
  v_branch_id uuid;
  v_request_hash text;
  v_return public.purchase_returns;
BEGIN
  IF v_actor_id IS NULL THEN
    RAISE EXCEPTION 'Authentication is required to return a purchase'
      USING ERRCODE = '28000';
  END IF;
  IF _idempotency_key IS NULL THEN
    RAISE EXCEPTION 'Purchase-return idempotency key is required'
      USING ERRCODE = '22023';
  END IF;
  IF NOT (
    public.has_permission(v_actor_id, _tenant_id, 'purchases.returns.create')
    OR public.has_permission(v_actor_id, _tenant_id, 'purchases.manage')
  ) THEN
    RAISE EXCEPTION 'Missing purchase-return permission'
      USING ERRCODE = '42501';
  END IF;

  SELECT p.branch_id INTO v_branch_id
  FROM public.purchases p
  WHERE p.id = _purchase_id AND p.tenant_id = _tenant_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Purchase not found in this tenant' USING ERRCODE = 'P0002';
  END IF;
  IF NOT private.can_access_branch(v_actor_id, _tenant_id, v_branch_id) THEN
    RAISE EXCEPTION 'You cannot return purchases from this branch'
      USING ERRCODE = '42501';
  END IF;

  v_request_hash := private.purchase_return_request_hash(
    _tenant_id, _purchase_id, btrim(_reason), _items
  );

  PERFORM pg_advisory_xact_lock(hashtextextended(
    _tenant_id::text || ':purchase-return:' || v_actor_id::text || ':' || _idempotency_key::text, 0
  ));

  SELECT r.* INTO v_return
  FROM public.purchase_returns r
  WHERE r.tenant_id = _tenant_id
    AND r.processed_by = v_actor_id
    AND r.idempotency_key = _idempotency_key
  FOR UPDATE;

  IF FOUND THEN
    IF v_return.idempotency_hash IS DISTINCT FROM v_request_hash THEN
      RAISE EXCEPTION 'Purchase-return idempotency key was already used with a different request'
        USING ERRCODE = '22023';
    END IF;
    RETURN v_return;
  END IF;

  v_return := private.create_purchase_return(
    _tenant_id, _purchase_id, _reason, _items
  );

  INSERT INTO private.idempotency_write_contexts(transaction_id, backend_pid, actor_id, table_name, row_id)
  VALUES (txid_current(), pg_backend_pid(), v_actor_id, 'public.purchase_returns', v_return.id);
  UPDATE public.purchase_returns r
     SET idempotency_key = _idempotency_key,
         idempotency_hash = v_request_hash
   WHERE r.id = v_return.id
     AND r.tenant_id = _tenant_id
     AND r.processed_by = v_actor_id
  RETURNING r.* INTO v_return;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Could not persist purchase-return idempotency key'
      USING ERRCODE = '40001';
  END IF;

  RETURN v_return;
END;
$function$;

REVOKE ALL ON FUNCTION private.create_purchase_return_idempotent(uuid,uuid,text,jsonb,uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.create_purchase_return_idempotent(uuid,uuid,text,jsonb,uuid) TO authenticated;

CREATE OR REPLACE FUNCTION private.create_expense_idempotent(
  _tenant_id uuid,
  _branch_id uuid,
  _user_id uuid,
  _amount numeric,
  _category_id uuid,
  _description text,
  _paid_at date,
  _idempotency_key uuid
)
RETURNS public.expenses
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
DECLARE
  v_actor_id uuid := auth.uid();
  v_request_hash text;
  v_expense_id uuid := gen_random_uuid();
  v_expense public.expenses;
BEGIN
  IF v_actor_id IS NULL OR _user_id IS DISTINCT FROM v_actor_id THEN
    RAISE EXCEPTION 'Expense creator must match the authenticated user'
      USING ERRCODE = '42501';
  END IF;
  IF _idempotency_key IS NULL THEN
    RAISE EXCEPTION 'Expense idempotency key is required'
      USING ERRCODE = '22023';
  END IF;
  IF _tenant_id IS NULL OR _amount IS NULL
     OR _amount <= 0 OR _amount::text IN ('NaN', 'Infinity', '-Infinity')
     OR _paid_at IS NULL THEN
    RAISE EXCEPTION 'Invalid expense amount or date'
      USING ERRCODE = '22023';
  END IF;
  IF NOT (
    public.has_permission(v_actor_id, _tenant_id, 'expenses.create')
    OR public.has_permission(v_actor_id, _tenant_id, 'expenses.manage')
  ) THEN
    RAISE EXCEPTION 'Missing expense create permission'
      USING ERRCODE = '42501';
  END IF;

  IF _branch_id IS NOT NULL THEN
    IF NOT private.can_access_branch(v_actor_id, _tenant_id, _branch_id)
       OR NOT EXISTS (
         SELECT 1 FROM public.branches b
         WHERE b.id = _branch_id AND b.tenant_id = _tenant_id
       ) THEN
      RAISE EXCEPTION 'Expense branch is outside the authenticated user scope'
        USING ERRCODE = '42501';
    END IF;
  ELSIF NOT private.can_manage_expenses(v_actor_id, _tenant_id)
     OR NOT private.can_access_creator_company(_tenant_id, v_actor_id) THEN
    RAISE EXCEPTION 'Company-wide expense is outside the authenticated user scope'
      USING ERRCODE = '42501';
  END IF;

  IF _category_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.expense_categories ec
    WHERE ec.id = _category_id AND ec.tenant_id = _tenant_id
  ) THEN
    RAISE EXCEPTION 'Expense category does not belong to this tenant'
      USING ERRCODE = '23503';
  END IF;

  v_request_hash := private.expense_request_hash(
    _tenant_id, _branch_id, _user_id, _amount, _category_id, _description, _paid_at
  );

  PERFORM pg_advisory_xact_lock(hashtextextended(
    _tenant_id::text || ':expense:' || _user_id::text || ':' || _idempotency_key::text, 0
  ));

  SELECT e.* INTO v_expense
  FROM public.expenses e
  WHERE e.tenant_id = _tenant_id
    AND e.user_id = _user_id
    AND e.idempotency_key = _idempotency_key
  FOR UPDATE;

  IF FOUND THEN
    IF v_expense.idempotency_hash IS DISTINCT FROM v_request_hash THEN
      RAISE EXCEPTION 'Expense idempotency key was already used with a different request'
        USING ERRCODE = '22023';
    END IF;
    RETURN v_expense;
  END IF;

  INSERT INTO private.idempotency_write_contexts(transaction_id, backend_pid, actor_id, table_name, row_id)
  VALUES (txid_current(), pg_backend_pid(), v_actor_id, 'public.expenses.insert', v_expense_id);

  INSERT INTO public.expenses (
    id, tenant_id, branch_id, user_id, amount, category_id, description, paid_at
  ) VALUES (
    v_expense_id, _tenant_id, _branch_id, _user_id, _amount, _category_id, NULLIF(btrim(_description), ''), _paid_at
  )
  RETURNING * INTO v_expense;

  INSERT INTO private.idempotency_write_contexts(transaction_id, backend_pid, actor_id, table_name, row_id)
  VALUES (txid_current(), pg_backend_pid(), v_actor_id, 'public.expenses', v_expense.id);

  UPDATE public.expenses e
     SET idempotency_key = _idempotency_key,
         idempotency_hash = v_request_hash
   WHERE e.id = v_expense.id
     AND e.tenant_id = _tenant_id
     AND e.user_id = _user_id
  RETURNING e.* INTO v_expense;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Could not persist expense idempotency key'
      USING ERRCODE = '40001';
  END IF;

  RETURN v_expense;
END;
$function$;

REVOKE ALL ON FUNCTION private.create_expense_idempotent(uuid,uuid,uuid,numeric,uuid,text,date,uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.create_expense_idempotent(uuid,uuid,uuid,numeric,uuid,text,date,uuid) TO authenticated;

CREATE OR REPLACE FUNCTION private.create_supplier_payment_idempotent(
  _tenant_id uuid,
  _branch_id uuid,
  _supplier_id uuid,
  _amount numeric,
  _payment_method text,
  _cash_session_id uuid,
  _reference text,
  _notes text,
  _idempotency_key uuid
)
RETURNS public.supplier_payments
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
DECLARE
  v_actor_id uuid := auth.uid();
  v_request_hash text;
  v_payment public.supplier_payments;
  v_supplier public.suppliers%ROWTYPE;
  v_session public.cash_sessions%ROWTYPE;
BEGIN
  IF v_actor_id IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
  END IF;
  IF _idempotency_key IS NULL OR _tenant_id IS NULL OR _branch_id IS NULL
     OR _supplier_id IS NULL OR _amount IS NULL
     OR _amount <= 0 OR _amount::text IN ('NaN', 'Infinity', '-Infinity')
     OR _payment_method IS NULL
     OR _payment_method NOT IN ('cash', 'card', 'transfer', 'cheque', 'other')
     OR (_payment_method = 'cash' AND _cash_session_id IS NULL)
     OR (_payment_method <> 'cash' AND _cash_session_id IS NOT NULL) THEN
    RAISE EXCEPTION 'Invalid supplier payment details'
      USING ERRCODE = '22023';
  END IF;

  IF NOT (
    public.is_super_owner(v_actor_id)
    OR public.has_permission(v_actor_id, _tenant_id, 'suppliers.manage')
  ) THEN
    RAISE EXCEPTION 'Missing suppliers.manage permission'
      USING ERRCODE = '42501';
  END IF;
  IF NOT private.can_access_branch(v_actor_id, _tenant_id, _branch_id) THEN
    RAISE EXCEPTION 'Supplier payment branch is outside the authenticated user scope'
      USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.branches b
    WHERE b.id = _branch_id AND b.tenant_id = _tenant_id
  ) THEN
    RAISE EXCEPTION 'Supplier payment branch does not belong to this tenant'
      USING ERRCODE = '23503';
  END IF;
  v_request_hash := private.supplier_payment_request_hash(
    _tenant_id, _branch_id, _supplier_id, v_actor_id, _amount,
    _payment_method, _cash_session_id, _reference, _notes
  );

  PERFORM pg_advisory_xact_lock(hashtextextended(
    _tenant_id::text || ':supplier-payment:' || v_actor_id::text || ':' || _idempotency_key::text, 0
  ));

  SELECT p.* INTO v_payment
  FROM public.supplier_payments p
  WHERE p.tenant_id = _tenant_id
    AND p.created_by = v_actor_id
    AND p.idempotency_key = _idempotency_key
  FOR UPDATE;

  IF FOUND THEN
    IF v_payment.idempotency_hash IS DISTINCT FROM v_request_hash THEN
      RAISE EXCEPTION 'Supplier payment idempotency key was reused with a different request'
        USING ERRCODE = '22023';
    END IF;
    RETURN v_payment;
  END IF;

  SELECT * INTO v_supplier
  FROM public.suppliers s
  WHERE s.id = _supplier_id AND s.tenant_id = _tenant_id
  FOR UPDATE;
  IF NOT FOUND OR NOT v_supplier.is_active THEN
    RAISE EXCEPTION 'Supplier is missing or inactive'
      USING ERRCODE = '23503';
  END IF;

  IF _payment_method = 'cash' THEN
    SELECT * INTO v_session
    FROM public.cash_sessions cs
    WHERE cs.id = _cash_session_id
      AND cs.tenant_id = _tenant_id
      AND cs.branch_id = _branch_id
    FOR UPDATE;
    IF NOT FOUND OR v_session.status <> 'open' THEN
      RAISE EXCEPTION 'Cash session is not open for this branch'
        USING ERRCODE = '55000';
    END IF;
    IF v_session.cashier_id <> v_actor_id
       AND NOT private.is_tenant_admin(v_actor_id, _tenant_id)
       AND NOT public.is_super_owner(v_actor_id) THEN
      RAISE EXCEPTION 'Cannot use another cashier session'
        USING ERRCODE = '42501';
    END IF;
  END IF;

  INSERT INTO public.supplier_payments (
    tenant_id, branch_id, supplier_id, amount, payment_method,
    reference, notes, created_by, cash_session_id
  ) VALUES (
    _tenant_id, _branch_id, _supplier_id, _amount, _payment_method,
    NULLIF(pg_catalog.btrim(_reference), ''),
    NULLIF(pg_catalog.btrim(_notes), ''),
    v_actor_id, _cash_session_id
  )
  RETURNING * INTO v_payment;

  INSERT INTO private.idempotency_write_contexts(
    transaction_id, backend_pid, actor_id, table_name, row_id
  ) VALUES (
    txid_current(), pg_backend_pid(), v_actor_id, 'public.supplier_payments', v_payment.id
  );

  UPDATE public.supplier_payments p
     SET idempotency_key = _idempotency_key,
         idempotency_hash = v_request_hash
   WHERE p.id = v_payment.id
     AND p.tenant_id = _tenant_id
     AND p.created_by = v_actor_id
  RETURNING p.* INTO v_payment;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Could not persist supplier payment idempotency key'
      USING ERRCODE = '40001';
  END IF;

  RETURN v_payment;
END;
$function$;

REVOKE ALL ON FUNCTION private.create_supplier_payment_idempotent(uuid,uuid,uuid,numeric,text,uuid,text,text,uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.create_supplier_payment_idempotent(uuid,uuid,uuid,numeric,text,uuid,text,text,uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.create_sale_refund_idempotent(
  _tenant_id uuid,
  _sale_id uuid,
  _reason text,
  _refund_method public.payment_method,
  _items jsonb,
  _idempotency_key uuid
)
RETURNS public.sale_refunds
LANGUAGE sql
SECURITY INVOKER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
  SELECT private.create_sale_refund_idempotent($1, $2, $3, $4, $5, $6);
$function$;

REVOKE ALL ON FUNCTION public.create_sale_refund_idempotent(uuid,uuid,text,public.payment_method,jsonb,uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.create_sale_refund_idempotent(uuid,uuid,text,public.payment_method,jsonb,uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.create_purchase_return_idempotent(
  _tenant_id uuid,
  _purchase_id uuid,
  _reason text,
  _items jsonb,
  _idempotency_key uuid
)
RETURNS public.purchase_returns
LANGUAGE sql
SECURITY INVOKER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
  SELECT private.create_purchase_return_idempotent($1, $2, $3, $4, $5);
$function$;

REVOKE ALL ON FUNCTION public.create_purchase_return_idempotent(uuid,uuid,text,jsonb,uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.create_purchase_return_idempotent(uuid,uuid,text,jsonb,uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.create_expense_idempotent(
  _tenant_id uuid,
  _branch_id uuid,
  _user_id uuid,
  _amount numeric,
  _category_id uuid,
  _description text,
  _paid_at date,
  _idempotency_key uuid
)
RETURNS public.expenses
LANGUAGE sql
SECURITY INVOKER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
  SELECT private.create_expense_idempotent($1, $2, $3, $4, $5, $6, $7, $8);
$function$;

REVOKE ALL ON FUNCTION public.create_expense_idempotent(uuid,uuid,uuid,numeric,uuid,text,date,uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.create_expense_idempotent(uuid,uuid,uuid,numeric,uuid,text,date,uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.create_supplier_payment_idempotent(
  _tenant_id uuid,
  _branch_id uuid,
  _supplier_id uuid,
  _amount numeric,
  _payment_method text,
  _cash_session_id uuid,
  _reference text,
  _notes text,
  _idempotency_key uuid
)
RETURNS public.supplier_payments
LANGUAGE sql
SECURITY INVOKER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
  SELECT private.create_supplier_payment_idempotent($1, $2, $3, $4, $5, $6, $7, $8, $9);
$function$;

REVOKE ALL ON FUNCTION public.create_supplier_payment_idempotent(uuid,uuid,uuid,numeric,text,uuid,text,text,uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.create_supplier_payment_idempotent(uuid,uuid,uuid,numeric,text,uuid,text,text,uuid) TO authenticated;

COMMIT;


-- END MIGRATION: 20261201140000_private_idempotency_implementations.sql


-- =====================================================================
-- SOURCE MIGRATION: 20261201150000_validate_inventory_quantity_nonnegative.sql
-- =====================================================================

-- Validate the existing non-negative inventory balance invariant against all rows.
-- Production read-only reconciliation on 2026-12-01 found no negative or non-finite balances.
BEGIN;

ALTER TABLE public.inventory
  VALIDATE CONSTRAINT inventory_quantity_nonnegative;

COMMIT;

-- END MIGRATION: 20261201150000_validate_inventory_quantity_nonnegative.sql


-- =====================================================================
-- SOURCE MIGRATION: 20261201160000_validate_leave_request_constraints.sql
-- =====================================================================

-- Validate existing leave-request invariants after read-only production reconciliation.
-- Production data check on 2026-12-01 found no invalid day counts, date ranges, or rejected_by references.
BEGIN;

ALTER TABLE public.leave_requests
  VALIDATE CONSTRAINT leave_requests_positive_days;

ALTER TABLE public.leave_requests
  VALIDATE CONSTRAINT leave_requests_valid_date_range;

ALTER TABLE public.leave_requests
  VALIDATE CONSTRAINT leave_requests_rejected_by_fkey;

COMMIT;

-- END MIGRATION: 20261201160000_validate_leave_request_constraints.sql


-- =====================================================================
-- SOURCE MIGRATION: 20261201170000_record_payroll_disbursements.sql
-- Record the actual payroll disbursement atomically with the paid state.
-- Cash disbursements are included in cash-session close calculations.
BEGIN;

-- One authoritative reconciliation check is shared by the RPC and trigger,
-- preventing both normal and direct status updates from paying corrupt runs.
CREATE OR REPLACE FUNCTION private.assert_payroll_run_reconciled(
  _tenant_id uuid,
  _run_id uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
DECLARE
  v_run public.payroll_runs%rowtype;
  v_item_count integer;
  v_items_gross numeric;
  v_items_net numeric;
  v_items_bonuses numeric;
  v_items_deductions numeric;
  v_invalid_items integer;
BEGIN
  SELECT * INTO v_run
    FROM public.payroll_runs
   WHERE id = _run_id
     AND tenant_id = _tenant_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Payroll run not found in the requested tenant'
      USING ERRCODE = 'P0002';
  END IF;

  SELECT count(*)::integer,
         round(coalesce(sum(pi.gross), 0), 2),
         round(coalesce(sum(pi.net), 0), 2),
         round(coalesce(sum(pi.bonuses_total), 0), 2),
         round(coalesce(sum(pi.deductions_total), 0), 2),
         count(*) FILTER (
           WHERE pi.gross::text IN ('NaN', 'Infinity', '-Infinity')
              OR pi.net::text IN ('NaN', 'Infinity', '-Infinity')
              OR pi.bonuses_total::text IN ('NaN', 'Infinity', '-Infinity')
              OR pi.deductions_total::text IN ('NaN', 'Infinity', '-Infinity')
              OR pi.gross < 0 OR pi.net < 0
              OR pi.bonuses_total < 0 OR pi.deductions_total < 0
              OR round(pi.net, 2) IS DISTINCT FROM round(pi.gross - pi.deductions_total, 2)
         )::integer
    INTO v_item_count, v_items_gross, v_items_net,
         v_items_bonuses, v_items_deductions, v_invalid_items
  FROM public.payroll_items pi
  WHERE pi.payroll_run_id = _run_id
    AND pi.tenant_id = _tenant_id;

  IF v_run.total_gross::text IN ('NaN', 'Infinity', '-Infinity')
     OR v_run.total_net::text IN ('NaN', 'Infinity', '-Infinity')
     OR v_run.total_bonuses::text IN ('NaN', 'Infinity', '-Infinity')
     OR v_run.total_deductions::text IN ('NaN', 'Infinity', '-Infinity')
     OR v_run.total_gross < 0 OR v_run.total_net < 0
     OR v_run.total_bonuses < 0 OR v_run.total_deductions < 0 THEN
    RAISE EXCEPTION 'Payroll run contains a non-finite total'
      USING ERRCODE = '23514';
  END IF;

  IF v_item_count = 0 THEN
    RAISE EXCEPTION 'Payroll cannot be paid without employee item snapshots'
      USING ERRCODE = '23514';
  END IF;

  IF v_items_gross IS DISTINCT FROM round(v_run.total_gross, 2)
     OR v_items_net IS DISTINCT FROM round(v_run.total_net, 2)
     OR v_items_bonuses IS DISTINCT FROM round(v_run.total_bonuses, 2)
     OR v_items_deductions IS DISTINCT FROM round(v_run.total_deductions, 2)
     OR v_invalid_items > 0 THEN
    RAISE EXCEPTION 'Payroll totals must reconcile with employee snapshots before payment'
      USING ERRCODE = '23514';
  END IF;
END;
$function$;

REVOKE ALL ON FUNCTION private.assert_payroll_run_reconciled(uuid, uuid)
  FROM PUBLIC, anon, authenticated, service_role;

ALTER TABLE public.payroll_runs
  ADD COLUMN paid_by uuid,
  ADD COLUMN payment_method public.payment_method,
  ADD COLUMN payment_reference text,
  ADD COLUMN cash_session_id uuid;

ALTER TABLE public.payroll_runs
  ADD CONSTRAINT payroll_runs_id_tenant_id_key UNIQUE (id, tenant_id);

ALTER TABLE public.expenses
  ADD COLUMN payroll_run_id uuid,
  ADD COLUMN payment_method public.payment_method,
  ADD COLUMN cash_session_id uuid,
  ADD COLUMN payment_reference text;

ALTER TABLE public.expenses
  ADD CONSTRAINT expenses_payroll_run_tenant_fkey
    FOREIGN KEY (payroll_run_id, tenant_id)
    REFERENCES public.payroll_runs(id, tenant_id) ON DELETE RESTRICT,
  ADD CONSTRAINT expenses_cash_session_scope_fkey
    FOREIGN KEY (cash_session_id, tenant_id, branch_id)
    REFERENCES public.cash_sessions(id, tenant_id, branch_id) ON DELETE RESTRICT,
  ADD CONSTRAINT expenses_payroll_payment_details_check CHECK (
    (payroll_run_id IS NULL AND payment_method IS NULL AND cash_session_id IS NULL AND payment_reference IS NULL)
    OR (payroll_run_id IS NOT NULL AND payment_method = 'cash' AND cash_session_id IS NOT NULL)
    OR (payroll_run_id IS NOT NULL AND payment_method IN ('card', 'transfer') AND cash_session_id IS NULL AND payment_reference IS NOT NULL)
  ),
  ADD CONSTRAINT expenses_payment_reference_length CHECK (
    payment_reference IS NULL OR length(payment_reference) <= 120
  );

CREATE UNIQUE INDEX expenses_tenant_payroll_run_unique
  ON public.expenses(tenant_id, payroll_run_id)
  WHERE payroll_run_id IS NOT NULL;

ALTER TABLE public.payroll_runs
  ADD CONSTRAINT payroll_runs_paid_by_fkey
    FOREIGN KEY (paid_by) REFERENCES auth.users(id) ON DELETE RESTRICT,
  ADD CONSTRAINT payroll_runs_cash_session_scope_fkey
    FOREIGN KEY (cash_session_id, tenant_id, branch_id)
    REFERENCES public.cash_sessions(id, tenant_id, branch_id) ON DELETE RESTRICT,
  ADD CONSTRAINT payroll_runs_payment_method_check
    CHECK (payment_method IS NULL OR payment_method IN ('cash', 'card', 'transfer')),
  ADD CONSTRAINT payroll_runs_payment_reference_length
    CHECK (payment_reference IS NULL OR length(payment_reference) <= 120);

CREATE OR REPLACE FUNCTION private.guard_payroll_expense_history()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
BEGIN
  IF TG_OP = 'DELETE' THEN
    IF OLD.payroll_run_id IS NOT NULL THEN
      RAISE EXCEPTION 'Payroll expense history is immutable; record a compensating transaction instead'
        USING ERRCODE = '55000';
    END IF;
    RETURN OLD;
  END IF;

  IF OLD.payroll_run_id IS NOT NULL OR NEW.payroll_run_id IS NOT NULL THEN
    IF to_jsonb(NEW) IS DISTINCT FROM to_jsonb(OLD) THEN
      RAISE EXCEPTION 'Payroll expense history is immutable; record a compensating transaction instead'
        USING ERRCODE = '55000';
    END IF;
  END IF;
  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION private.guard_payroll_expense_history()
  FROM PUBLIC, anon, authenticated, service_role;

DROP TRIGGER IF EXISTS expenses_zz_guard_payroll_history ON public.expenses;
CREATE TRIGGER expenses_zz_guard_payroll_history
  BEFORE UPDATE OR DELETE ON public.expenses
  FOR EACH ROW EXECUTE FUNCTION private.guard_payroll_expense_history();

CREATE OR REPLACE FUNCTION private.guard_payroll_paid_transition()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
DECLARE
  v_session public.cash_sessions%rowtype;
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF NEW.status = 'paid' THEN
      RAISE EXCEPTION 'Payroll runs must be approved and paid through the validated payment flow'
        USING ERRCODE = '42501';
    END IF;
    RETURN NEW;
  END IF;

  IF OLD.status = 'paid' THEN
    IF NEW.status IS DISTINCT FROM OLD.status
       OR NEW.paid_at IS DISTINCT FROM OLD.paid_at
       OR NEW.paid_by IS DISTINCT FROM OLD.paid_by
       OR NEW.payment_method IS DISTINCT FROM OLD.payment_method
       OR NEW.payment_reference IS DISTINCT FROM OLD.payment_reference
       OR NEW.cash_session_id IS DISTINCT FROM OLD.cash_session_id THEN
      RAISE EXCEPTION 'Paid payroll history is immutable; record a compensating transaction instead'
        USING ERRCODE = '55000';
    END IF;
    RETURN NEW;
  END IF;

  IF NEW.status = 'paid' THEN
    IF OLD.status <> 'approved' THEN
      RAISE EXCEPTION 'Only an approved payroll run can be paid'
        USING ERRCODE = '55000';
    END IF;
    IF auth.uid() IS NULL OR NEW.paid_by IS DISTINCT FROM auth.uid() THEN
      RAISE EXCEPTION 'Payroll payment actor must match the authenticated user'
        USING ERRCODE = '42501';
    END IF;
    IF NOT public.has_permission(auth.uid(), NEW.tenant_id, 'payroll.approve') THEN
      RAISE EXCEPTION 'Permission denied: payroll.approve'
        USING ERRCODE = '42501';
    END IF;
    PERFORM private.assert_payroll_run_reconciled(NEW.tenant_id, NEW.id);
    IF NEW.paid_at IS NULL OR NEW.payment_method IS NULL THEN
      RAISE EXCEPTION 'Payroll payment timestamp and method are required'
        USING ERRCODE = '22023';
    END IF;

    IF NEW.payment_method = 'cash' THEN
      IF NEW.branch_id IS NULL OR NEW.cash_session_id IS NULL THEN
        RAISE EXCEPTION 'Cash payroll payments require a branch-specific open cash session'
          USING ERRCODE = '22023';
      END IF;

      SELECT * INTO v_session
        FROM public.cash_sessions
       WHERE id = NEW.cash_session_id
         AND tenant_id = NEW.tenant_id
         AND branch_id = NEW.branch_id
       FOR UPDATE;

      IF NOT FOUND OR v_session.status <> 'open' THEN
        RAISE EXCEPTION 'Payroll cash session is not open for this branch'
          USING ERRCODE = '55000';
      END IF;
      IF v_session.cashier_id <> auth.uid()
         AND NOT private.is_tenant_admin(auth.uid(), NEW.tenant_id)
         AND NOT public.is_super_owner(auth.uid()) THEN
        RAISE EXCEPTION 'You cannot use another cashier cash session'
          USING ERRCODE = '42501';
      END IF;
      IF NOT private.can_access_branch(auth.uid(), NEW.tenant_id, NEW.branch_id) THEN
        RAISE EXCEPTION 'Payroll branch access denied'
          USING ERRCODE = '42501';
      END IF;
      IF NEW.payment_reference IS NOT NULL AND length(NEW.payment_reference) > 120 THEN
        RAISE EXCEPTION 'Payment reference is too long'
          USING ERRCODE = '22023';
      END IF;
    ELSIF NEW.payment_method IN ('card', 'transfer') THEN
      IF NEW.cash_session_id IS NOT NULL OR nullif(btrim(NEW.payment_reference), '') IS NULL THEN
        RAISE EXCEPTION 'Non-cash payroll payments require a reference and cannot use a cash session'
          USING ERRCODE = '22023';
      END IF;
    ELSE
      RAISE EXCEPTION 'Unsupported payroll payment method'
        USING ERRCODE = '22023';
    END IF;
  END IF;

  RETURN NEW;
END;
$function$;

CREATE TRIGGER payroll_runs_guard_paid_transition
BEFORE INSERT OR UPDATE OF status, paid_at, paid_by, payment_method, payment_reference, cash_session_id
ON public.payroll_runs
FOR EACH ROW
EXECUTE FUNCTION private.guard_payroll_paid_transition();

CREATE OR REPLACE FUNCTION private.mark_payroll_paid(
  _tenant_id uuid,
  _run_id uuid,
  _payment_method public.payment_method,
  _cash_session_id uuid,
  _payment_reference text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_run public.payroll_runs%rowtype;
  v_reference text := nullif(btrim(_payment_reference), '');
  v_expense_category_id uuid;
  v_expense_id uuid;
  v_expense_amount numeric;
  v_expense_method public.payment_method;
  v_expense_session_id uuid;
  v_expense_reference text;
BEGIN
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;
  IF NOT public.has_permission(v_actor, _tenant_id, 'payroll.approve') THEN
    RAISE EXCEPTION 'Permission denied: payroll.approve' USING ERRCODE = '42501';
  END IF;
  IF _payment_method NOT IN ('cash', 'card', 'transfer') THEN
    RAISE EXCEPTION 'Unsupported payroll payment method' USING ERRCODE = '22023';
  END IF;
  IF v_reference IS NOT NULL AND length(v_reference) > 120 THEN
    RAISE EXCEPTION 'Payment reference is too long' USING ERRCODE = '22023';
  END IF;
  IF _payment_method IN ('card', 'transfer') AND v_reference IS NULL THEN
    RAISE EXCEPTION 'A payment reference is required for card and bank transfer payments' USING ERRCODE = '22023';
  END IF;
  IF _payment_method <> 'cash' AND _cash_session_id IS NOT NULL THEN
    RAISE EXCEPTION 'Only cash payroll payments may use a cash session' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_run
    FROM public.payroll_runs
   WHERE id = _run_id
     AND tenant_id = _tenant_id
   FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Payroll run not found in this tenant' USING ERRCODE = 'P0002';
  END IF;
  IF NOT private.can_access_payroll_run_record(_tenant_id, _run_id) THEN
    RAISE EXCEPTION 'Payroll run access denied' USING ERRCODE = '42501';
  END IF;

  IF v_run.status = 'paid' THEN
    IF v_run.payment_method = _payment_method
       AND v_run.cash_session_id IS NOT DISTINCT FROM _cash_session_id
       AND v_run.payment_reference IS NOT DISTINCT FROM v_reference THEN
      SELECT e.id INTO v_expense_id
        FROM public.expenses e
       WHERE e.tenant_id = _tenant_id
         AND e.payroll_run_id = _run_id;
      RETURN jsonb_build_object(
        'run_id', v_run.id,
        'status', v_run.status,
        'paid_at', v_run.paid_at,
        'expense_id', v_expense_id,
        'already_paid', true
      );
    END IF;
    RAISE EXCEPTION 'Payroll run has already been paid with different payment details'
      USING ERRCODE = '55000';
  END IF;

  IF v_run.status <> 'approved' THEN
    RAISE EXCEPTION 'Only an approved payroll run can be paid' USING ERRCODE = '55000';
  END IF;
  PERFORM private.assert_payroll_run_reconciled(_tenant_id, _run_id);
  IF v_run.total_net IS NULL OR v_run.total_net <= 0 OR v_run.total_net::text IN ('NaN', 'Infinity', '-Infinity') THEN
    RAISE EXCEPTION 'Payroll net amount must be greater than zero' USING ERRCODE = '22023';
  END IF;

  IF _payment_method = 'cash' THEN
    IF v_run.branch_id IS NULL OR _cash_session_id IS NULL THEN
      RAISE EXCEPTION 'Cash payroll payments require a branch-specific open cash session' USING ERRCODE = '22023';
    END IF;
  END IF;

  INSERT INTO public.expense_categories (tenant_id, name, sort_order)
  VALUES (_tenant_id, 'الرواتب والأجور', 0)
  ON CONFLICT (tenant_id, name) DO NOTHING;

  SELECT ec.id INTO v_expense_category_id
    FROM public.expense_categories ec
   WHERE ec.tenant_id = _tenant_id
     AND ec.name = 'الرواتب والأجور';

  INSERT INTO public.expenses (
    tenant_id, branch_id, category_id, user_id, amount, description, paid_at,
    payroll_run_id, payment_method, cash_session_id, payment_reference
  ) VALUES (
    _tenant_id, v_run.branch_id, v_expense_category_id, v_actor, v_run.total_net,
    format('صرف رواتب شهر %s/%s', lpad(v_run.period_month::text, 2, '0'), v_run.period_year),
    current_date, v_run.id, _payment_method, _cash_session_id, v_reference
  )
  ON CONFLICT (tenant_id, payroll_run_id) WHERE payroll_run_id IS NOT NULL
  DO NOTHING
  RETURNING id INTO v_expense_id;

  IF v_expense_id IS NULL THEN
    SELECT e.id, e.amount, e.payment_method, e.cash_session_id, e.payment_reference
      INTO v_expense_id, v_expense_amount, v_expense_method,
           v_expense_session_id, v_expense_reference
      FROM public.expenses e
     WHERE e.tenant_id = _tenant_id
       AND e.payroll_run_id = _run_id
     FOR UPDATE;
    IF NOT FOUND
       OR v_expense_amount IS DISTINCT FROM v_run.total_net
       OR v_expense_method IS DISTINCT FROM _payment_method
       OR v_expense_session_id IS DISTINCT FROM _cash_session_id
       OR v_expense_reference IS DISTINCT FROM v_reference THEN
      RAISE EXCEPTION 'Existing payroll expense does not match the requested disbursement'
        USING ERRCODE = '23514';
    END IF;
  END IF;

  UPDATE public.payroll_runs
     SET status = 'paid',
         paid_at = now(),
         paid_by = v_actor,
         payment_method = _payment_method,
         payment_reference = v_reference,
         cash_session_id = _cash_session_id,
         updated_at = now()
   WHERE id = v_run.id
     AND tenant_id = v_run.tenant_id;

  RETURN jsonb_build_object(
    'run_id', v_run.id,
    'status', 'paid',
    'paid_at', now(),
    'expense_id', v_expense_id,
    'already_paid', false
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.mark_payroll_paid(
  _tenant_id uuid,
  _run_id uuid,
  _payment_method public.payment_method,
  _cash_session_id uuid,
  _payment_reference text
)
RETURNS jsonb
LANGUAGE sql
SECURITY INVOKER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
  SELECT private.mark_payroll_paid(
    _tenant_id, _run_id, _payment_method, _cash_session_id, _payment_reference
  );
$function$;

REVOKE ALL ON FUNCTION private.mark_payroll_paid(uuid,uuid,public.payment_method,uuid,text)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.mark_payroll_paid(uuid,uuid,public.payment_method,uuid,text)
  TO authenticated;

REVOKE ALL ON FUNCTION public.mark_payroll_paid(uuid,uuid,public.payment_method,uuid,text)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.mark_payroll_paid(uuid,uuid,public.payment_method,uuid,text)
  TO authenticated;

CREATE OR REPLACE FUNCTION private.close_cash_session(
  _session_id uuid,
  _closing_balance numeric
)
RETURNS public.cash_sessions
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
DECLARE
  v_session public.cash_sessions%rowtype;
  v_expected numeric(12,2);
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;
  IF _closing_balance IS NULL OR _closing_balance < 0 OR _closing_balance = 'NaN'::numeric THEN
    RAISE EXCEPTION 'Closing balance must be zero or greater' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_session
    FROM public.cash_sessions
   WHERE id = _session_id
   FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Cash session not found' USING ERRCODE = 'P0002';
  END IF;
  IF NOT public.has_permission(auth.uid(), v_session.tenant_id, 'cash.close') THEN
    RAISE EXCEPTION 'Permission denied: cash.close' USING ERRCODE = '42501';
  END IF;
  IF v_session.status <> 'open' THEN
    RAISE EXCEPTION 'Cash session is already closed' USING ERRCODE = '55000';
  END IF;
  IF NOT private.can_access_branch(auth.uid(), v_session.tenant_id, v_session.branch_id) THEN
    RAISE EXCEPTION 'Branch access denied' USING ERRCODE = '42501';
  END IF;
  IF auth.uid() <> v_session.cashier_id
     AND NOT private.is_tenant_admin(auth.uid(), v_session.tenant_id) THEN
    RAISE EXCEPTION 'You cannot close this cashier session' USING ERRCODE = '42501';
  END IF;

  SELECT round(
      v_session.opening_balance
      + coalesce((SELECT sum(p.amount) FROM public.payments p
        JOIN public.sales s ON s.id = p.sale_id
        WHERE s.session_id = v_session.id AND s.tenant_id = v_session.tenant_id
          AND s.status IN ('completed','refunded') AND p.method = 'cash'), 0)
      - coalesce((SELECT sum(r.total) FROM public.sale_refunds r
        WHERE r.cash_session_id = v_session.id AND r.tenant_id = v_session.tenant_id
          AND r.refund_method = 'cash'), 0)
      - coalesce((SELECT sum(sp.amount) FROM public.supplier_payments sp
        WHERE sp.cash_session_id = v_session.id AND sp.tenant_id = v_session.tenant_id
          AND sp.branch_id = v_session.branch_id AND sp.payment_method = 'cash'), 0)
      + coalesce((SELECT sum(cp.amount) FROM public.customer_payments cp
        WHERE cp.cash_session_id = v_session.id AND cp.tenant_id = v_session.tenant_id
          AND cp.branch_id = v_session.branch_id AND cp.method = 'cash'), 0)
      - coalesce((SELECT sum(pr.total_net) FROM public.payroll_runs pr
        WHERE pr.cash_session_id = v_session.id AND pr.tenant_id = v_session.tenant_id
          AND pr.branch_id = v_session.branch_id AND pr.status = 'paid'
          AND pr.payment_method = 'cash'), 0),
      2
    ) INTO v_expected;

  UPDATE public.cash_sessions
     SET status = 'closed',
         closing_balance = _closing_balance,
         expected_cash = v_expected,
         cash_difference = round(_closing_balance - v_expected, 2),
         closed_at = now(),
         updated_at = now()
   WHERE id = v_session.id
  RETURNING * INTO v_session;

  RETURN v_session;
END;
$function$;

COMMIT;

-- END MIGRATION: 20261201170000_record_payroll_disbursements.sql


-- SOURCE MIGRATION: 20261201180000_immutable_payroll_financial_history.sql
-- Protect generated and posted payroll snapshots from post-generation edits.
-- Rejected runs may release source compensation rows only through the trusted
-- service-role rejection flow, after the item snapshots have been preserved.
BEGIN;

CREATE OR REPLACE FUNCTION private.guard_payroll_financial_history()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
DECLARE
  v_run_status text;
  v_item_count integer;
  v_items_gross numeric;
  v_items_net numeric;
  v_items_bonuses numeric;
  v_items_deductions numeric;
  v_invalid_items integer;
BEGIN
  IF TG_TABLE_NAME = 'payroll_runs' THEN
    IF TG_OP = 'DELETE' THEN
      RAISE EXCEPTION 'Payroll runs are permanent financial history'
        USING ERRCODE = '55000';
    END IF;

    IF OLD.status = 'draft' AND NEW.status = 'approved' THEN
      SELECT count(*)::integer,
             round(coalesce(sum(pi.gross), 0), 2),
             round(coalesce(sum(pi.net), 0), 2),
             round(coalesce(sum(pi.bonuses_total), 0), 2),
             round(coalesce(sum(pi.deductions_total), 0), 2),
             count(*) FILTER (
               WHERE pi.gross < 0 OR pi.net < 0
                  OR pi.bonuses_total < 0 OR pi.deductions_total < 0
                  OR round(pi.net, 2) IS DISTINCT FROM round(pi.gross - pi.deductions_total, 2)
             )::integer
        INTO v_item_count, v_items_gross, v_items_net,
             v_items_bonuses, v_items_deductions, v_invalid_items
      FROM public.payroll_items pi
      WHERE pi.payroll_run_id = NEW.id
        AND pi.tenant_id = NEW.tenant_id;

      IF v_item_count = 0 THEN
        RAISE EXCEPTION 'Payroll cannot be approved without employee item snapshots'
          USING ERRCODE = '23514';
      END IF;

      IF v_items_gross IS DISTINCT FROM round(NEW.total_gross, 2)
         OR v_items_net IS DISTINCT FROM round(NEW.total_net, 2)
         OR v_items_bonuses IS DISTINCT FROM round(NEW.total_bonuses, 2)
         OR v_items_deductions IS DISTINCT FROM round(NEW.total_deductions, 2)
         OR v_invalid_items > 0 THEN
        RAISE EXCEPTION 'Payroll totals must match employee item snapshots before approval'
          USING ERRCODE = '23514';
      END IF;
    END IF;

    IF OLD.status IN ('paid', 'rejected')
       AND (to_jsonb(NEW) - 'updated_at') IS DISTINCT FROM (to_jsonb(OLD) - 'updated_at') THEN
      RAISE EXCEPTION 'Paid and rejected payroll runs are immutable financial history'
        USING ERRCODE = '55000';
    END IF;
    RETURN NEW;
  END IF;

  IF TG_TABLE_NAME = 'payroll_items' THEN
    IF TG_OP = 'DELETE' THEN
      RAISE EXCEPTION 'Payroll item snapshots cannot be deleted'
        USING ERRCODE = '55000';
    END IF;

    SELECT r.status
      INTO v_run_status
      FROM public.payroll_runs r
     WHERE r.id = OLD.payroll_run_id
       AND r.tenant_id = OLD.tenant_id
     FOR UPDATE;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Payroll item parent run was not found'
        USING ERRCODE = '23503';
    END IF;

    IF v_run_status IN ('paid', 'rejected') THEN
      RAISE EXCEPTION 'Paid and rejected payroll item snapshots are immutable'
        USING ERRCODE = '55000';
    END IF;

    -- The rejection routine may backfill historical bonus/deduction details
    -- before it releases the source rows. No other item update is permitted.
    IF auth.role() IS DISTINCT FROM 'service_role'
       OR (to_jsonb(NEW) - ARRAY['bonus_details', 'deduction_details', 'updated_at'])
          IS DISTINCT FROM
          (to_jsonb(OLD) - ARRAY['bonus_details', 'deduction_details', 'updated_at']) THEN
      RAISE EXCEPTION 'Payroll item snapshots may only be backfilled by the trusted rejection flow'
        USING ERRCODE = '55000';
    END IF;
    RETURN NEW;
  END IF;

  IF TG_TABLE_NAME IN ('bonuses', 'deductions') THEN
    IF OLD.payroll_item_id IS NULL THEN
      IF TG_OP = 'DELETE' THEN
        RETURN OLD;
      END IF;
      RETURN NEW;
    END IF;

    SELECT r.status
      INTO v_run_status
      FROM public.payroll_items pi
      JOIN public.payroll_runs r
        ON r.id = pi.payroll_run_id
       AND r.tenant_id = pi.tenant_id
     WHERE pi.id = OLD.payroll_item_id
       AND pi.tenant_id = OLD.tenant_id
     FOR UPDATE OF r;

    IF NOT FOUND OR v_run_status IN ('paid', 'rejected') THEN
      RAISE EXCEPTION 'Compensation linked to posted or rejected payroll history is immutable'
        USING ERRCODE = '55000';
    END IF;

    -- Rejection is the sole allowed unlink path. It runs with the service-role
    -- claim and may change only payroll_item_id, never the source values.
    IF TG_OP = 'UPDATE'
       AND NEW.payroll_item_id IS NULL
       AND auth.role() = 'service_role'
       AND (to_jsonb(NEW) - ARRAY['payroll_item_id', 'updated_at'])
           IS NOT DISTINCT FROM
           (to_jsonb(OLD) - ARRAY['payroll_item_id', 'updated_at']) THEN
      RETURN NEW;
    END IF;

    RAISE EXCEPTION 'Linked bonuses and deductions cannot be edited or deleted; reject the payroll run to release them'
      USING ERRCODE = '55000';
  END IF;

  RAISE EXCEPTION 'Unexpected table for payroll financial-history guard: %', TG_TABLE_NAME
    USING ERRCODE = '55000';
END;
$function$;

REVOKE ALL ON FUNCTION private.guard_payroll_financial_history()
  FROM PUBLIC, anon, authenticated, service_role;

DROP TRIGGER IF EXISTS payroll_runs_zz_guard_financial_history ON public.payroll_runs;
CREATE TRIGGER payroll_runs_zz_guard_financial_history
  BEFORE UPDATE OR DELETE ON public.payroll_runs
  FOR EACH ROW EXECUTE FUNCTION private.guard_payroll_financial_history();

DROP TRIGGER IF EXISTS payroll_items_zz_guard_financial_history ON public.payroll_items;
CREATE TRIGGER payroll_items_zz_guard_financial_history
  BEFORE UPDATE OR DELETE ON public.payroll_items
  FOR EACH ROW EXECUTE FUNCTION private.guard_payroll_financial_history();

DROP TRIGGER IF EXISTS bonuses_zz_guard_payroll_linked_history ON public.bonuses;
CREATE TRIGGER bonuses_zz_guard_payroll_linked_history
  BEFORE UPDATE OR DELETE ON public.bonuses
  FOR EACH ROW EXECUTE FUNCTION private.guard_payroll_financial_history();

DROP TRIGGER IF EXISTS deductions_zz_guard_payroll_linked_history ON public.deductions;
CREATE TRIGGER deductions_zz_guard_payroll_linked_history
  BEFORE UPDATE OR DELETE ON public.deductions
  FOR EACH ROW EXECUTE FUNCTION private.guard_payroll_financial_history();

COMMENT ON FUNCTION private.guard_payroll_financial_history() IS
  'Prevents edits to paid/rejected payroll runs and snapshots; permits only trusted rejection backfills and compensation unlinking.';

COMMIT;

-- END MIGRATION: 20261201180000_immutable_payroll_financial_history.sql


-- BEGIN MIGRATION: 20261203010000_create_default_company_during_onboarding.sql
-- Ensure every newly onboarded tenant has a company to own its first branch.
-- Tenant, owner membership, profile scope and default company are one transaction.
BEGIN;

CREATE OR REPLACE FUNCTION public.create_tenant_with_owner(
  _name text,
  _currency text,
  _tax_rate numeric
)
RETURNS public.tenants
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_tenant public.tenants%ROWTYPE;
  v_profile_rows integer;
  v_name text := btrim(COALESCE(_name, ''));
  v_currency text := upper(btrim(COALESCE(_currency, '')));
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  IF length(v_name) < 2 OR length(v_name) > 100 THEN
    RAISE EXCEPTION 'Tenant name must contain 2 to 100 characters'
      USING ERRCODE = '22023';
  END IF;

  IF v_currency !~ '^[A-Z]{3,5}$' THEN
    RAISE EXCEPTION 'Currency code must contain 3 to 5 uppercase letters'
      USING ERRCODE = '22023';
  END IF;

  IF _tax_rate IS NULL OR _tax_rate < 0 OR _tax_rate > 100 THEN
    RAISE EXCEPTION 'Tax rate must be between 0 and 100'
      USING ERRCODE = '22023';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.user_roles WHERE user_id = v_user_id
  ) THEN
    RAISE EXCEPTION 'This account already belongs to a tenant'
      USING ERRCODE = '23505';
  END IF;

  INSERT INTO public.tenants (name, currency, tax_rate, owner_id)
  VALUES (v_name, v_currency, _tax_rate, v_user_id)
  RETURNING * INTO v_tenant;

  INSERT INTO public.companies (tenant_id, name)
  VALUES (v_tenant.id, v_tenant.name);

  INSERT INTO public.user_roles (user_id, tenant_id, role)
  VALUES (v_user_id, v_tenant.id, 'owner');

  UPDATE public.profiles
     SET tenant_id = v_tenant.id,
         branch_id = NULL
   WHERE id = v_user_id;

  GET DIAGNOSTICS v_profile_rows = ROW_COUNT;
  IF v_profile_rows = 0 THEN
    RAISE EXCEPTION 'Profile row is missing for the authenticated user'
      USING ERRCODE = 'P0002';
  END IF;

  RETURN v_tenant;
END;
$function$;

REVOKE ALL ON FUNCTION public.create_tenant_with_owner(text, text, numeric) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.create_tenant_with_owner(text, text, numeric) FROM anon;
REVOKE ALL ON FUNCTION public.create_tenant_with_owner(text, text, numeric) FROM authenticated;
GRANT EXECUTE ON FUNCTION public.create_tenant_with_owner(text, text, numeric) TO authenticated;

COMMIT;

-- END MIGRATION: 20261203010000_create_default_company_during_onboarding.sql

-- BEGIN MIGRATION: 20261203020000_cash_session_expected_preview.sql
-- Secure server-side preview for the cash-session expected balance.
-- It mirrors close_cash_session and reads cash ledgers without exposing their rows.
BEGIN;

CREATE OR REPLACE FUNCTION public.get_cash_session_expected(_session_id uuid)
RETURNS numeric
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
DECLARE
  v_session public.cash_sessions%rowtype;
  v_expected numeric(12,2);
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_session
    FROM public.cash_sessions
   WHERE id = _session_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Cash session not found' USING ERRCODE = 'P0002';
  END IF;
  IF v_session.status <> 'open' THEN
    RAISE EXCEPTION 'Cash session is already closed' USING ERRCODE = '55000';
  END IF;
  IF NOT public.has_permission(auth.uid(), v_session.tenant_id, 'cash.close') THEN
    RAISE EXCEPTION 'Permission denied: cash.close' USING ERRCODE = '42501';
  END IF;
  IF NOT private.can_access_branch(auth.uid(), v_session.tenant_id, v_session.branch_id) THEN
    RAISE EXCEPTION 'Branch access denied' USING ERRCODE = '42501';
  END IF;
  IF auth.uid() <> v_session.cashier_id
     AND NOT private.is_tenant_admin(auth.uid(), v_session.tenant_id) THEN
    RAISE EXCEPTION 'You cannot view this cashier session balance' USING ERRCODE = '42501';
  END IF;

  SELECT round(
      v_session.opening_balance
      + coalesce((SELECT sum(p.amount) FROM public.payments p
        JOIN public.sales s ON s.id = p.sale_id
        WHERE s.session_id = v_session.id AND s.tenant_id = v_session.tenant_id
          AND s.status IN ('completed','refunded') AND p.method = 'cash'), 0)
      - coalesce((SELECT sum(r.total) FROM public.sale_refunds r
        WHERE r.cash_session_id = v_session.id AND r.tenant_id = v_session.tenant_id
          AND r.refund_method = 'cash'), 0)
      - coalesce((SELECT sum(sp.amount) FROM public.supplier_payments sp
        WHERE sp.cash_session_id = v_session.id AND sp.tenant_id = v_session.tenant_id
          AND sp.branch_id = v_session.branch_id AND sp.payment_method = 'cash'), 0)
      + coalesce((SELECT sum(cp.amount) FROM public.customer_payments cp
        WHERE cp.cash_session_id = v_session.id AND cp.tenant_id = v_session.tenant_id
          AND cp.branch_id = v_session.branch_id AND cp.method = 'cash'), 0)
      - coalesce((SELECT sum(pr.total_net) FROM public.payroll_runs pr
        WHERE pr.cash_session_id = v_session.id AND pr.tenant_id = v_session.tenant_id
          AND pr.branch_id = v_session.branch_id AND pr.status = 'paid'
          AND pr.payment_method = 'cash'), 0),
      2
    ) INTO v_expected;

  RETURN v_expected;
END;
$function$;

REVOKE ALL ON FUNCTION public.get_cash_session_expected(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_cash_session_expected(uuid) TO authenticated;

COMMIT;

-- END MIGRATION: 20261203020000_cash_session_expected_preview.sql
