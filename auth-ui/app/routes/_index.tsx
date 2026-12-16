import { redirect, type LoaderFunctionArgs } from 'react-router';
import { ceremonyParams } from '@/resources/edin-password-login.server';
export function loader({ request }: LoaderFunctionArgs) {
  const { requestId, organization } = ceremonyParams(new URL(request.url).searchParams);
  const query = new URLSearchParams();
  if (requestId) query.set('requestId', requestId);
  if (organization) query.set('organization', organization);
  return redirect('/login' + (query.size ? '?' + query.toString() : ''));
}
export default function Index() { return null; }
