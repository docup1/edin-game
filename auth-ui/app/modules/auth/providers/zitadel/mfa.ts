import type { ZitadelCtx } from './context';
import { create } from '@zitadel/client';
import {
  UserService, RegisterTOTPRequestSchema, VerifyTOTPRegistrationRequestSchema,
  AddOTPSMSRequestSchema, AddOTPEmailRequestSchema, HumanMFAInitSkippedRequestSchema,
} from '@zitadel/proto/zitadel/user/v2/user_service_pb';

export function registerTotp(
  ctx: ZitadelCtx,
  userId: string
): Promise<{ uri: string; secret: string }> {
  const users = ctx.svc(UserService);
  return ctx.call(async () => {
    const req = create(RegisterTOTPRequestSchema, { userId });
    const resp = await users.registerTOTP(req, {});
    return { uri: resp.uri, secret: resp.secret };
  });
}

export async function verifyTotp(ctx: ZitadelCtx, userId: string, code: string): Promise<void> {
  const users = ctx.svc(UserService);
  await ctx.call(async () => {
    const req = create(VerifyTOTPRegistrationRequestSchema, { userId, code });
    await users.verifyTOTPRegistration(req, {});
  });
}

export async function addOtpEmail(ctx: ZitadelCtx, userId: string): Promise<void> {
  const users = ctx.svc(UserService);
  await ctx.call(async () => {
    const req = create(AddOTPEmailRequestSchema, { userId });
    await users.addOTPEmail(req, {});
  });
}

export async function addOtpSms(ctx: ZitadelCtx, userId: string): Promise<void> {
  const users = ctx.svc(UserService);
  await ctx.call(async () => {
    const req = create(AddOTPSMSRequestSchema, { userId });
    await users.addOTPSMS(req, {});
  });
}

export async function setMfaInitSkipped(ctx: ZitadelCtx, userId: string): Promise<void> {
  // Proto RPC: UserService.HumanMFAInitSkipped (humanMFAInitSkipped on the generated client)
  // Request: HumanMFAInitSkippedRequest { userId: string }
  // Writes the skip timestamp on the human user, surfaced back as User.mfaInitSkippedAt via toUser().
  const users = ctx.svc(UserService);
  await ctx.call(async () => {
    const req = create(HumanMFAInitSkippedRequestSchema, { userId });
    await users.humanMFAInitSkipped(req, {});
  });
}
