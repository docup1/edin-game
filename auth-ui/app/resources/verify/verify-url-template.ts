import { APP_BASENAME } from '@/resources/shared/app-basename';

interface EmailLinkInput {
  origin: string;
  requestId?: string;
}

function emailLink(input: EmailLinkInput, path: string): string {
  const placeholders = 'code={{.Code}}&userId={{.UserID}}&organization={{.OrgID}}';
  const extra = input.requestId ? '&requestId=' + encodeURIComponent(input.requestId) : '';
  return input.origin + APP_BASENAME + path + '?' + placeholders + extra;
}

export function signupCompleteUrlTemplate(input: EmailLinkInput): string {
  return emailLink(input, '/signup/complete');
}

export function verifyUrlTemplate(input: EmailLinkInput & { path?: string }): string {
  return emailLink(input, input.path ?? '/password/new');
}
