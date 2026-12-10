// supabase/functions/admin-provision-account/index.ts
// Edge Function administrativa para consultar cuentas registradas y
// aprovisionar roles privilegiados ('store', 'driver') y registros en `stores`.
//
// Seguridad:
// - Requiere `ADMIN_PROVISION_SECRET` en el servidor (header `x-admin-secret`).
// - Utiliza `SUPABASE_SERVICE_ROLE_KEY` exclusivamente en el servidor.
// - No debilita RLS ni permite autorregistro como comercio o repartidor.

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

type Role = 'client' | 'store' | 'driver' | 'event_provider';

interface ListAccountsPayload {
  action: 'list_accounts';
  limit?: number;
}

interface AssignStorePayload {
  action: 'assign_store';
  userId?: string;
  email?: string;
  storeName: string;
  storeAddress: string;
  description?: string;
  phone?: string;
  latitude?: number;
  longitude?: number;
  isOpen?: boolean;
  hasOwnDelivery?: boolean;
  allowsExternalDelivery?: boolean;
  allowsPickup?: boolean;
}

interface AssignDriverPayload {
  action: 'assign_driver';
  userId?: string;
  email?: string;
}

interface CreateAccountPayload {
  action: 'create_account';
  email: string;
  password: string;
  name: string;
  role?: Role;
  dateOfBirth?: string;
  storeName?: string;
  storeAddress?: string;
}

type AdminPayload =
  | ListAccountsPayload
  | AssignStorePayload
  | AssignDriverPayload
  | CreateAccountPayload;

function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

function constantTimeEquals(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) {
    diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  }
  return diff === 0;
}

Deno.serve(async (req: Request): Promise<Response> => {
  if (req.method !== 'POST') {
    return jsonResponse({ error: 'method_not_allowed' }, 405);
  }

  const supabaseUrl = Deno.env.get('SUPABASE_URL') ?? '';
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '';
  const adminSecret = Deno.env.get('ADMIN_PROVISION_SECRET') ?? '';

  if (!supabaseUrl || !serviceRoleKey || !adminSecret) {
    return jsonResponse(
      { error: 'server_misconfigured: faltan variables de entorno requeridas.' },
      500,
    );
  }

  const providedSecret = req.headers.get('x-admin-secret') ?? '';
  if (!providedSecret || !constantTimeEquals(providedSecret, adminSecret)) {
    return jsonResponse({ error: 'unauthorized' }, 401);
  }

  let payload: AdminPayload;
  try {
    payload = (await req.json()) as AdminPayload;
  } catch {
    return jsonResponse({ error: 'invalid_json' }, 400);
  }

  const supabaseAdmin = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  async function resolveUserId(
    userId?: string,
    email?: string,
  ): Promise<string | null> {
    if (userId && userId.trim().length > 0) return userId.trim();
    if (!email || email.trim().length === 0) return null;

    const { data, error } = await supabaseAdmin
      .from('profiles')
      .select('id')
      .eq('email', email.trim().toLowerCase())
      .maybeSingle();

    if (error || !data) return null;
    return data.id as string;
  }

  switch (payload.action) {
    case 'list_accounts': {
      const limit = Math.min(Math.max(payload.limit ?? 50, 1), 200);
      const { data: profiles, error: profilesError } = await supabaseAdmin
        .from('profiles')
        .select('id, email, name, role, is_active, driver_status, created_at')
        .order('created_at', { ascending: false })
        .limit(limit);

      if (profilesError) {
        return jsonResponse({ error: profilesError.message }, 500);
      }

      const { data: stores, error: storesError } = await supabaseAdmin
        .from('stores')
        .select('id, owner_id, name, address, is_open, is_active');

      if (storesError) {
        return jsonResponse({ error: storesError.message }, 500);
      }

      return jsonResponse({ profiles: profiles ?? [], stores: stores ?? [] });
    }

    case 'assign_store': {
      const targetId = await resolveUserId(payload.userId, payload.email);
      if (!targetId) {
        return jsonResponse(
          { error: 'user_not_found: indica un userId o email válido.' },
          404,
        );
      }

      const storeName = payload.storeName?.trim() ?? '';
      const storeAddress = payload.storeAddress?.trim() ?? '';
      if (!storeName || !storeAddress) {
        return jsonResponse(
          { error: 'invalid_store: storeName y storeAddress son obligatorios.' },
          400,
        );
      }

      const { error: roleError } = await supabaseAdmin.rpc(
        'admin_set_user_role',
        { p_user_id: targetId, p_role: 'store' },
      );
      if (roleError) {
        return jsonResponse({ error: roleError.message }, 400);
      }

      const { data: updatedProfile, error: activateError } = await supabaseAdmin
        .from('profiles')
        .update({ is_active: true })
        .eq('id', targetId)
        .select('id, email, name, role, is_active')
        .single();

      if (activateError) {
        return jsonResponse({ error: activateError.message }, 500);
      }

      const { data: existingStore } = await supabaseAdmin
        .from('stores')
        .select('*')
        .eq('owner_id', targetId)
        .maybeSingle();

      if (existingStore) {
        return jsonResponse({
          profile: updatedProfile,
          store: existingStore,
          createdStore: false,
        });
      }

      const hasOwn = payload.hasOwnDelivery ?? false;
      const allowsExt = payload.allowsExternalDelivery ?? true;
      const allowsPickup = payload.allowsPickup ?? true;
      if (!hasOwn && !allowsExt && !allowsPickup) {
        return jsonResponse(
          {
            error:
              'invalid_store: el comercio debe habilitar al menos una modalidad de entrega.',
          },
          400,
        );
      }

      const { data: createdStore, error: storeError } = await supabaseAdmin
        .from('stores')
        .insert({
          owner_id: targetId,
          name: storeName,
          address: storeAddress,
          description: payload.description?.trim() ?? '',
          phone: payload.phone?.trim() ?? '',
          latitude: payload.latitude ?? null,
          longitude: payload.longitude ?? null,
          is_open: payload.isOpen ?? true,
          has_own_delivery: hasOwn,
          allows_external_delivery: allowsExt,
          allows_pickup: allowsPickup,
          is_active: true,
        })
        .select('*')
        .single();

      if (storeError) {
        return jsonResponse({ error: storeError.message }, 400);
      }

      return jsonResponse({
        profile: updatedProfile,
        store: createdStore,
        createdStore: true,
      });
    }

    case 'assign_driver': {
      const targetId = await resolveUserId(payload.userId, payload.email);
      if (!targetId) {
        return jsonResponse(
          { error: 'user_not_found: indica un userId o email válido.' },
          404,
        );
      }

      const { error: roleError } = await supabaseAdmin.rpc(
        'admin_set_user_role',
        { p_user_id: targetId, p_role: 'driver' },
      );
      if (roleError) {
        return jsonResponse({ error: roleError.message }, 400);
      }

      const { data: updatedProfile, error: updateError } = await supabaseAdmin
        .from('profiles')
        .update({ driver_status: 'offline', is_active: true })
        .eq('id', targetId)
        .select('id, email, name, role, is_active, driver_status')
        .single();

      if (updateError) {
        return jsonResponse({ error: updateError.message }, 500);
      }

      return jsonResponse({ profile: updatedProfile });
    }

    case 'create_account': {
      const email = payload.email?.trim().toLowerCase() ?? '';
      const password = payload.password ?? '';
      const name = payload.name?.trim() ?? '';
      const targetRole: Role = payload.role ?? 'client';

      if (!email || password.length < 6 || !name) {
        return jsonResponse(
          {
            error:
              'invalid_account: email, password (>= 6 caracteres) y name son obligatorios.',
          },
          400,
        );
      }

      const allowedRoles: Role[] = [
        'client',
        'store',
        'driver',
        'event_provider',
      ];
      if (!allowedRoles.includes(targetRole)) {
        return jsonResponse({ error: 'invalid_role' }, 400);
      }

      const { data: created, error: createError } =
        await supabaseAdmin.auth.admin.createUser({
          email,
          password,
          email_confirm: true,
          user_metadata: {
            name,
            ...(payload.dateOfBirth
              ? { date_of_birth: payload.dateOfBirth }
              : {}),
          },
        });

      if (createError || !created.user) {
        return jsonResponse(
          { error: createError?.message ?? 'No se pudo crear el usuario.' },
          400,
        );
      }

      const newUserId = created.user.id;

      if (targetRole === 'client') {
        const { data: clientProfile } = await supabaseAdmin
          .from('profiles')
          .update({
            is_active: true,
            email_verified: true,
            ...(payload.dateOfBirth
              ? { date_of_birth: payload.dateOfBirth }
              : {}),
          })
          .eq('id', newUserId)
          .select('id, email, name, role, is_active, date_of_birth')
          .single();

        return jsonResponse({ profile: clientProfile }, 201);
      }

      const { error: roleError } = await supabaseAdmin.rpc(
        'admin_set_user_role',
        { p_user_id: newUserId, p_role: targetRole },
      );
      if (roleError) {
        return jsonResponse({ error: roleError.message }, 400);
      }

      const profilePatch: Record<string, unknown> = {
        is_active: true,
        email_verified: true,
      };
      if (targetRole === 'driver') {
        profilePatch.driver_status = 'offline';
      }

      const { data: updatedProfile, error: patchError } = await supabaseAdmin
        .from('profiles')
        .update(profilePatch)
        .eq('id', newUserId)
        .select('id, email, name, role, is_active, driver_status')
        .single();

      if (patchError) {
        return jsonResponse({ error: patchError.message }, 500);
      }

      if (targetRole === 'store') {
        const storeName = payload.storeName?.trim() ?? '';
        const storeAddress = payload.storeAddress?.trim() ?? '';
        if (!storeName || !storeAddress) {
          return jsonResponse(
            {
              error:
                'invalid_store: storeName y storeAddress son obligatorios para role=store.',
            },
            400,
          );
        }

        const { data: storeRow, error: storeErr } = await supabaseAdmin
          .from('stores')
          .insert({
            owner_id: newUserId,
            name: storeName,
            address: storeAddress,
            is_open: true,
            allows_external_delivery: true,
            allows_pickup: true,
            is_active: true,
          })
          .select('*')
          .single();

        if (storeErr) {
          return jsonResponse({ error: storeErr.message }, 400);
        }

        return jsonResponse(
          { profile: updatedProfile, store: storeRow },
          201,
        );
      }

      return jsonResponse({ profile: updatedProfile }, 201);
    }

    default:
      return jsonResponse({ error: 'unsupported_action' }, 400);
  }
});
