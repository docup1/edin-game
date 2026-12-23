import { gameAuthReturn, gameLoginRedirect, gameReturnUrl } from '@/resources/edin-auth-return.server';
import { trustedAppOrigin } from '@/server/infra/app-origin.server';
import type { LoaderFunctionArgs } from 'react-router';

export async function loader({ request }: LoaderFunctionArgs) {
  const origin = trustedAppOrigin(request);
  const destination = gameReturnUrl(new URL(request.url).searchParams.get('redirect_url'), origin);
  const cookie = await gameAuthReturn.serialize({ destination, retried: false });
  return gameLoginRedirect(origin, destination, cookie);
}

export default function Start() { return null; }
