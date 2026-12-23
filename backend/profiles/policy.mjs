import { createHash } from 'node:crypto';

export function validNickname(value) {
  return typeof value === 'string' && value === value.normalize('NFC') &&
    /^[\p{Script=Cyrillic}\p{Script=Latin}0-9_]{3,24}$/u.test(value);
}

export function identityUuid(issuer, subject) {
  const hash = createHash('sha256').update(`${[...issuer].length}:${issuer}${subject}`).digest('hex').slice(0, 32);
  return `${hash.slice(0, 8)}-${hash.slice(8, 12)}-${hash.slice(12, 16)}-${hash.slice(16, 20)}-${hash.slice(20)}`;
}
