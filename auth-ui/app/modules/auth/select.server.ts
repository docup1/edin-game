import type { AuthProvider } from './auth-provider';
import { ZitadelAuthProvider } from '@/modules/auth/providers/zitadel';
import { env } from '@/server/infra/env.server';

export interface SelectOpts {
  AUTH_PROVIDER?: string;
  serviceUrl?: string;
  serviceToken?: string;
}

export function getAuthProvider(opts: SelectOpts = {}): AuthProvider {
  if ((opts.AUTH_PROVIDER ?? env.AUTH_PROVIDER ?? 'zitadel') !== 'zitadel') {
    throw new Error('Only ZITADEL is supported');
  }
  return new ZitadelAuthProvider({
    serviceUrl: opts.serviceUrl ?? env.ZITADEL_API_URL,
    serviceToken: opts.serviceToken ?? env.ZITADEL_SERVICE_USER_TOKEN ?? '',
  });
}
