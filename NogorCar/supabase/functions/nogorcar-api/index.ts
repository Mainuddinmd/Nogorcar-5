// NogorCar backend router — single Supabase Edge Function replacing all
// Firebase Cloud Functions callables. Request:  {action, params}
// Response: {ok: true, data} | {error: {code, message}}
// Auth: Bearer <GoTrue access token> (optional for register/login/etc.).
// Cron actions (runExpirySweep/runReminders) require x-cron-secret;
// bootstrapAdmin requires x-setup-token.

import {
  admin,
  ApiError,
  Ctx,
  env,
  newCtx,
} from "./lib/util.ts";
import * as auth from "./lib/auth.ts";
import * as applications from "./lib/applications.ts";
import * as adminActions from "./lib/admin.ts";
import * as gps from "./lib/gps.ts";
import * as reminders from "./lib/reminders.ts";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-cron-secret, x-setup-token",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {...CORS, "Content-Type": "application/json"},
  });
}

const HTTP_FOR_CODE: Record<string, number> = {
  "invalid-argument": 400,
  unauthenticated: 401,
  "permission-denied": 403,
  "not-found": 404,
  "already-exists": 409,
  "failed-precondition": 400,
  "resource-exhausted": 429,
  unavailable: 503,
  internal: 500,
};

type Handler = (ctx: Ctx, data: Record<string, unknown>, headers: Headers) => Promise<unknown>;

const ACTIONS: Record<string, Handler> = {
  registerUser: (ctx, d) => auth.registerUser(ctx, d),
  loginUser: (ctx, d) => auth.loginUser(ctx, d),
  adminLogin: (ctx, d) => auth.adminLogin(ctx, d),
  bootstrapAdmin: (ctx, d, h) => auth.bootstrapAdmin(ctx, d, h),
  changePassword: (ctx, d) => auth.changePassword(ctx, d),
  updateMyProfile: (ctx, d) => auth.updateMyProfile(ctx, d),
  deleteMyAccount: (ctx, d) => auth.deleteMyAccount(ctx, d),
  registerFcmToken: (ctx, d) => auth.registerFcmToken(ctx, d),
  unregisterFcmToken: (ctx, d) => auth.unregisterFcmToken(ctx, d),
  logoutAll: (ctx) => auth.logoutAll(ctx),

  submitGpsApplication: (ctx, d) => applications.submitGpsApplication(ctx, d),
  submitAuctionApplication: (ctx, d) => applications.submitAuctionApplication(ctx, d),

  adminSavePublicConfig: (ctx, d) => adminActions.adminSavePublicConfig(ctx, d),
  adminSaveReminderText: (ctx, d) => adminActions.adminSaveReminderText(ctx, d),
  adminSavePopup: (ctx, d) => adminActions.adminSavePopup(ctx, d),
  adminSendNotice: (ctx, d) => adminActions.adminSendNotice(ctx, d),
  adminApproveGps: (ctx, d) => adminActions.adminApproveGps(ctx, d),
  adminRejectApplication: (ctx, d) => adminActions.adminRejectApplication(ctx, d),
  adminListGpsDevices: (ctx, d) => adminActions.adminListGpsDevices(ctx, d),
  adminRunGps: (ctx, d) => adminActions.adminRunGps(ctx, d),
  adminSetAuctionStatus: (ctx, d) => adminActions.adminSetAuctionStatus(ctx, d),
  adminBlockUser: (ctx, d) => adminActions.adminBlockUser(ctx, d),
  adminResetPassword: (ctx, d) => adminActions.adminResetPassword(ctx, d),
  adminRewardReferral: (ctx, d) => adminActions.adminRewardReferral(ctx, d),
  adminCloudinarySign: (ctx, d) => adminActions.adminCloudinarySign(ctx, d),

  gpsLogin: (ctx, d) => gps.gpsLogin(ctx, d),
  gpsObjects: (ctx) => gps.gpsObjects(ctx),
  gpsProxy: (ctx, d) => gps.gpsProxy(ctx, d),
};

const CRON_ACTIONS = new Set(["runExpirySweep", "runReminders"]);

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response(null, {headers: CORS});
  }
  if (req.method !== "POST") {
    return json(405, {error: {code: "invalid-argument", message: "POST only"}});
  }
  try {
    const body = (await req.json().catch(() => ({}))) as Record<string, unknown>;
    const action = String(body.action ?? "");
    const data = (body.params ?? {}) as Record<string, unknown>;

    // Cron guard.
    if (CRON_ACTIONS.has(action)) {
      const secret = env("CRON_SECRET");
      if (!secret || req.headers.get("x-cron-secret") !== secret) {
        return json(401, {error: {code: "unauthenticated", message: "cron secret ভুল"}});
      }
      const result = action === "runExpirySweep"
        ? await reminders.runExpirySweep()
        : await reminders.runReminders();
      return json(200, {ok: true, data: result});
    }

    const handler = ACTIONS[action];
    if (!handler) {
      return json(400, {error: {code: "invalid-argument", message: "অজানা action"}});
    }

    // Resolve the caller (if a token was sent) via GoTrue.
    const ctx = newCtx();
    const authHeader = req.headers.get("Authorization") ?? "";
    const token = authHeader.replace(/^Bearer\s+/i, "").trim();
    if (token) {
      const {data: userData} = await admin().auth.getUser(token);
      if (userData?.user) ctx.userId = userData.user.id;
    }

    const result = await handler(ctx, data, req.headers);
    return json(200, {ok: true, data: result});
  } catch (e) {
    if (e instanceof ApiError) {
      return json(HTTP_FOR_CODE[e.code] ?? 400, {
        error: {code: e.code, message: e.message},
      });
    }
    console.error("nogorcar-api error:", e);
    return json(500, {
      error: {code: "internal", message: "কিছু ভুল হয়েছে, আবার চেষ্টা করুন"},
    });
  }
});
