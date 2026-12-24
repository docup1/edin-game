import { checkSignupNickname, signupProof, validNickname } from '@/resources/edin-profile-signup.server';
import { ProviderError } from '@/modules/auth/types';
import { providerForRequest } from '@/server/auth-context.server';
import { assertCsrf } from '@/server/csrf';
import { data, type ActionFunctionArgs } from 'react-router';

export async function action({ request }: ActionFunctionArgs) {
  const form = await request.formData();
  await assertCsrf(request, form);
  const proof = await signupProof.parse(request.headers.get('cookie'));
  if (form.get('intent') === 'verify') {
    const userId = String(form.get('userId') ?? '');
    const code = String(form.get('code') ?? '');
    if (!/^[a-zA-Z0-9_-]{1,200}$/.test(userId) || !code || code.length > 512)
      return data({ state: 'link' as const }, { status: 400 });
    try {
      if (proof?.userId !== userId || proof?.code !== code) {
        await providerForRequest(request).verifyEmail(userId, code);
      }
      return data({ state: 'verified' as const }, {
        headers: { 'set-cookie': await signupProof.serialize({ userId, code }), 'cache-control': 'no-store' },
      });
    } catch (error) {
      return data({ state: error instanceof ProviderError ? 'link' as const : 'unavailable' as const }, { status: 400 });
    }
  }
  const nickname = String(form.get('nickname') ?? '').trim().normalize('NFC');
  if (!proof?.userId || !validNickname(nickname)) return data({ state: 'invalid' as const, nickname }, { status: 400 });
  try {
    const available = await checkSignupNickname(proof.userId, nickname);
    return data({ state: available ? 'available' as const : 'taken' as const, nickname }, {
      headers: { 'cache-control': 'no-store' },
    });
  } catch {
    return data({ state: 'check-unavailable' as const, nickname }, { status: 503 });
  }
}
